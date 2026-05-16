--[[
    BossEncounter - boss 2-phase state machine, AI moveset shell, and encounter telemetry.

    Fantasy: "Phán Quan Chuông Câm" — Kiếp Ảnh vỡ đôi của vị Đăng Phong Giả đầu tiên.
    Phase 1 (Stone Verdict): tests basic discipline. Phase 2 (Broken Chronicle): tests greed and composure.
    Boss must win because the player read wrong, or greed, or mismanaged resources.
    NOT because of chaos, RNG, or visual cheat.
]]
-- selene: allow(incorrect_standard_library_use)

local DungeonDefinitions
local TelemetryService

if script then
    DungeonDefinitions = require(script.Parent.Parent.Parent.Shared.Dungeon.DungeonDefinitions)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
else
    DungeonDefinitions = require('../../shared/Dungeon/DungeonDefinitions')
    TelemetryService = require('../Services/TelemetryService')
end

local BossEncounter = {}

--============================================
--  Types
--============================================

export type BossState = 'idle' | 'intro' | 'phase1' | 'transition' | 'phase2' | 'defeated'

export type BossSession = {
    sessionId: string,
    bossId: string,
    instanceId: string,
    state: BossState,
    currentPhaseIndex: number,
    healthMax: number,
    healthCurrent: number,
    startedAt: number,
    phase1ClearedAt: number?,
    defeatedAt: number?,
    movesetCooldown: number,
    currentMove: string?,
    -- Telemetry accumulators
    totalDamageReceived: number,
    parryAttemptsByPlayer: { [string]: number },
    successfulParriesByPlayer: { [string]: number },
    earlyParryAttempts: number,
    greedPunishDeaths: number,
    staminaCollapseDeaths: number,
    -- Move history
    moveLog: { MoveLogEntry },
}

export type MoveLogEntry = {
    timestamp: number,
    moveTag: string,
    quality: string?,
    playersHit: { string },
}

--============================================
--  Session storage
--============================================

local sessions: { [string]: BossSession } = {}

--============================================
--  Phase resolution (existing helper — kept)
--============================================

function BossEncounter.resolvePhase(bossId: string, healthRatio: number): number
    local boss = DungeonDefinitions.getBoss(bossId)
    if not boss then
        return 1
    end

    for _, phase in ipairs(boss.phases) do
        if healthRatio >= phase.healthThreshold then
            return phase.index
        end
    end

    return boss.phases[#boss.phases].index
end

--============================================
--  Session lifecycle
--============================================

function BossEncounter.createSession(
    sessionId: string,
    instanceId: string,
    bossId: string,
    healthMax: number
): (boolean, string?)
    if sessions[sessionId] then
        return false, 'session_exists'
    end

    local bossDef = DungeonDefinitions.getBoss(bossId)
    if not bossDef then
        return false, 'unknown_boss'
    end

    sessions[sessionId] = {
        sessionId = sessionId,
        bossId = bossId,
        instanceId = instanceId,
        state = 'idle',
        currentPhaseIndex = 1,
        healthMax = healthMax,
        healthCurrent = healthMax,
        startedAt = 0,
        phase1ClearedAt = nil,
        defeatedAt = nil,
        movesetCooldown = 0,
        currentMove = nil,
        totalDamageReceived = 0,
        parryAttemptsByPlayer = {},
        successfulParriesByPlayer = {},
        earlyParryAttempts = 0,
        greedPunishDeaths = 0,
        staminaCollapseDeaths = 0,
        moveLog = {},
    } :: BossSession

    TelemetryService.emit('boss_session_created', {
        sessionId = sessionId,
        bossId = bossId,
        instanceId = instanceId,
    })

    return true, nil
end

function BossEncounter.getSession(sessionId: string): BossSession?
    return sessions[sessionId]
end

function BossEncounter.startEncounter(sessionId: string): (boolean, string?)
    local session = sessions[sessionId]
    if not session then
        return false, 'session_not_found'
    end

    if session.state ~= 'idle' then
        return false, string.format('wrong_state: %s', session.state)
    end

    session.state = 'intro'
    session.startedAt = os.time()

    TelemetryService.emit('boss_intro_started', {
        sessionId = sessionId,
        bossId = session.bossId,
        instanceId = session.instanceId,
    })

    return true, nil
end

--============================================
--  Phase transitions
--============================================

function BossEncounter.enterPhase1(sessionId: string): (boolean, string?)
    local session = sessions[sessionId]
    if not session then
        return false, 'session_not_found'
    end

    if session.state ~= 'intro' then
        return false, string.format('wrong_state: %s', session.state)
    end

    session.state = 'phase1'
    session.currentPhaseIndex = 1
    session.movesetCooldown = 0

    local bossDef = DungeonDefinitions.getBoss(session.bossId)
    local phase1Tag = bossDef and bossDef.phases[1] and bossDef.phases[1].movesetTag
        or 'stone_verdict'

    TelemetryService.emit('boss_phase1_started', {
        sessionId = sessionId,
        movesetTag = phase1Tag,
        instanceId = session.instanceId,
    })

    return true, nil
end

function BossEncounter.triggerPhaseTransition(sessionId: string): (boolean, string?)
    local session = sessions[sessionId]
    if not session then
        return false, 'session_not_found'
    end

    if session.state ~= 'phase1' then
        return false, string.format('wrong_state: expected phase1, got %s', session.state)
    end

    session.state = 'transition'
    session.phase1ClearedAt = os.time()

    local elapsedPhase1 = (session.phase1ClearedAt :: number) - session.startedAt

    TelemetryService.emit('boss_phase_transition', {
        sessionId = sessionId,
        fromPhase = 1,
        toPhase = 2,
        phase1DurationSeconds = elapsedPhase1,
        instanceId = session.instanceId,
    })

    return true, nil
end

function BossEncounter.enterPhase2(sessionId: string): (boolean, string?)
    local session = sessions[sessionId]
    if not session then
        return false, 'session_not_found'
    end

    if session.state ~= 'transition' then
        return false, string.format('wrong_state: expected transition, got %s', session.state)
    end

    session.state = 'phase2'
    session.currentPhaseIndex = 2
    session.movesetCooldown = 0
    session.currentMove = nil

    local bossDef = DungeonDefinitions.getBoss(session.bossId)
    local phase2Tag = bossDef and bossDef.phases[2] and bossDef.phases[2].movesetTag
        or 'broken_chronicle'

    TelemetryService.emit('boss_phase2_started', {
        sessionId = sessionId,
        movesetTag = phase2Tag,
        instanceId = session.instanceId,
    })

    return true, nil
end

function BossEncounter.onBossDefeated(sessionId: string): (boolean, string?)
    local session = sessions[sessionId]
    if not session then
        return false, 'session_not_found'
    end

    if session.state ~= 'phase2' then
        return false, string.format('wrong_state: expected phase2, got %s', session.state)
    end

    session.state = 'defeated'
    session.defeatedAt = os.time()

    local totalDuration = (session.defeatedAt :: number) - session.startedAt
    local phase1ClearedAt = session.phase1ClearedAt or session.startedAt
    local phase1Duration = phase1ClearedAt - session.startedAt
    local phase2Duration = (session.defeatedAt :: number) - phase1ClearedAt

    TelemetryService.emit('boss_defeated', {
        sessionId = sessionId,
        bossId = session.bossId,
        instanceId = session.instanceId,
        totalDurationSeconds = totalDuration,
        phase1DurationSeconds = phase1Duration,
        phase2DurationSeconds = phase2Duration,
        totalDamageReceived = session.totalDamageReceived,
        earlyParryAttempts = session.earlyParryAttempts,
        greedPunishDeaths = session.greedPunishDeaths,
        staminaCollapseDeaths = session.staminaCollapseDeaths,
    })

    return true, nil
end

--============================================
--  Health management
--============================================

function BossEncounter.applyDamage(
    sessionId: string,
    damage: number,
    sourcePlayerId: string?
): number
    local session = sessions[sessionId]
    if not session then
        return 0
    end

    if session.state == 'defeated' or session.state == 'idle' then
        return 0
    end

    session.healthCurrent = math.max(0, session.healthCurrent - damage)
    session.totalDamageReceived += damage

    if sourcePlayerId then
        session.parryAttemptsByPlayer[sourcePlayerId] = (
            session.parryAttemptsByPlayer[sourcePlayerId] or 0
        ) + 1
    end

    -- Check phase transition
    local healthRatio = session.healthCurrent / session.healthMax
    local newPhaseIndex = BossEncounter.resolvePhase(session.bossId, healthRatio)

    if newPhaseIndex == 2 and session.currentPhaseIndex == 1 and session.state == 'phase1' then
        BossEncounter.triggerPhaseTransition(sessionId)
    end

    TelemetryService.emit('boss_damage_applied', {
        sessionId = sessionId,
        damage = damage,
        remainingHealth = session.healthCurrent,
        healthRatio = healthRatio,
        sourcePlayerId = sourcePlayerId,
    })

    return session.healthCurrent
end

function BossEncounter.setHealth(sessionId: string, health: number): boolean
    local session = sessions[sessionId]
    if not session then
        return false
    end

    session.healthCurrent = math.max(0, math.min(health, session.healthMax))
    return true
end

function BossEncounter.getHealthRatio(sessionId: string): number?
    local session = sessions[sessionId]
    if not session then
        return nil
    end
    return session.healthCurrent / session.healthMax
end

--============================================
--  Move logging (pedagogical record)
--============================================

function BossEncounter.logMove(
    sessionId: string,
    moveTag: string,
    quality: string?,
    playersHit: { string }?
): boolean
    local session = sessions[sessionId]
    if not session then
        return false
    end

    table.insert(session.moveLog, {
        timestamp = os.time(),
        moveTag = moveTag,
        quality = quality,
        playersHit = playersHit or {},
    })

    return true
end

--============================================
--  Telemetry accumulators
--============================================

function BossEncounter.onSuccessfulParry(sessionId: string, playerId: string): boolean
    local session = sessions[sessionId]
    if not session then
        return false
    end

    session.successfulParriesByPlayer[playerId] = (session.successfulParriesByPlayer[playerId] or 0)
        + 1
    return true
end

function BossEncounter.onEarlyParryAttempt(sessionId: string): boolean
    local session = sessions[sessionId]
    if not session then
        return false
    end

    session.earlyParryAttempts += 1
    TelemetryService.emit('boss_early_parry', {
        sessionId = sessionId,
        earlyParryTotal = session.earlyParryAttempts,
    })
    return true
end

function BossEncounter.onGreedPunishDeath(sessionId: string): boolean
    local session = sessions[sessionId]
    if not session then
        return false
    end

    session.greedPunishDeaths += 1
    TelemetryService.emit('boss_greed_punish_death', {
        sessionId = sessionId,
        greedPunishTotal = session.greedPunishDeaths,
    })
    return true
end

function BossEncounter.onStaminaCollapse(sessionId: string): boolean
    local session = sessions[sessionId]
    if not session then
        return false
    end

    session.staminaCollapseDeaths += 1
    TelemetryService.emit('boss_stamina_collapse_death', {
        sessionId = sessionId,
        staminaCollapseTotal = session.staminaCollapseDeaths,
    })
    return true
end

--============================================
--  Encounter summary (for internal review)
--============================================

function BossEncounter.buildEncounterSummary(sessionId: string): any?
    local session = sessions[sessionId]
    if not session then
        return nil
    end

    local outcome: string
    if session.state == 'defeated' then
        outcome = 'cleared'
    else
        outcome = 'wipe'
    end

    local phase1Duration = 0
    local phase2Duration = 0

    if session.phase1ClearedAt then
        phase1Duration = session.phase1ClearedAt - session.startedAt
        if session.defeatedAt then
            phase2Duration = session.defeatedAt - session.phase1ClearedAt
        end
    end

    local wipeReason: string? = nil
    if outcome == 'wipe' then
        if session.staminaCollapseDeaths > session.greedPunishDeaths then
            wipeReason = 'StaminaCollapse'
        else
            wipeReason = 'GreedPunish'
        end
    end

    -- Build per-player parry accuracy
    local playerAccuracy: { [string]: number } = {}
    for playerId, attempts in pairs(session.parryAttemptsByPlayer) do
        local successes = session.successfulParriesByPlayer[playerId] or 0
        playerAccuracy[playerId] = attempts > 0 and (successes / attempts) or 0
    end

    return {
        sessionId = sessionId,
        bossId = session.bossId,
        instanceId = session.instanceId,
        outcome = outcome,
        wipeReason = wipeReason,
        totalDurationSeconds = (session.defeatedAt or os.time()) - session.startedAt,
        phase1DurationSeconds = phase1Duration,
        phase2DurationSeconds = phase2Duration,
        totalDamageReceived = session.totalDamageReceived,
        earlyParryAttempts = session.earlyParryAttempts,
        greedPunishDeaths = session.greedPunishDeaths,
        staminaCollapseDeaths = session.staminaCollapseDeaths,
        playerParryAccuracy = playerAccuracy,
        moveLogCount = #session.moveLog,
        currentState = session.state,
    }
end

--============================================
--  Cleanup
--============================================

function BossEncounter.endSession(sessionId: string): (boolean, string?)
    local session = sessions[sessionId]
    if not session then
        return false, 'session_not_found'
    end

    -- Emit final summary before cleanup
    local summary = BossEncounter.buildEncounterSummary(sessionId)
    if summary then
        TelemetryService.emit('boss_session_ended', summary)
    end

    sessions[sessionId] = nil
    return true, nil
end

function BossEncounter.cleanupAllSessions(): number
    local count = 0
    for sessionId in pairs(sessions) do
        sessions[sessionId] = nil
        count += 1
    end
    return count
end

return BossEncounter
