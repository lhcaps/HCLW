--[[
    DungeonService - locked pre-alpha dungeon lifecycle shell.
    State machine: Warmup → InRun → EliteActive → EliteCleared → ExtractionOpen → BossOpen → RewardResolve → Archived

    Fantasy: Liệt Cảnh Chuông Câm — the world tests if you can read the rhythm of death.
    Dungeon is not a farm map; it is a Trial that records your decisions.
]]
-- selene: allow(incorrect_standard_library_use)

local DungeonDefinitions
local CorruptionService
local TelemetryService

if script then
    DungeonDefinitions = require(script.Parent.Parent.Parent.Shared.Dungeon.DungeonDefinitions)
    CorruptionService = require(script.Parent.Parent.Progression.CorruptionService)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
else
    DungeonDefinitions = require('../../shared/Dungeon/DungeonDefinitions')
    CorruptionService = require('../Progression/CorruptionService')
    TelemetryService = require('../Services/TelemetryService')
end

local RunService = if script then game:GetService('RunService') else nil

local DungeonService = {}

-- Run state table keyed by instanceId
local runs: { [string]: any } = {}
-- Heartbeat connection
local dungeonTickConnection: RBXScriptConnection? = nil
-- Run cleanup: runs older than this are force-archived
local STALE_RUN_TTL_SECONDS = 7200

--[[ Phase transition order — enforced by state machine ]]
local PHASE_ORDER: { [string]: number } = {
    warmup = 1,
    in_run = 2,
    elite_active = 3,
    elite_cleared = 4,
    extraction_open = 5,
    boss_open = 6,
    boss_cleared = 7,
    reward_resolve = 8,
    archived = 9,
}

--[[ Per-run heartbeat state ]]
local runElapsed: { [string]: number } = {}

--============================================
--  Run Manifest factory
--============================================

local function newRunManifest(instanceId: string, dungeonId: string, players: { any }): any
    local definition = DungeonDefinitions.getDungeon(dungeonId)
    return {
        manifestId = instanceId,
        instanceId = instanceId,
        dungeonId = dungeonId,
        sliceId = dungeonId,
        runSeed = math.random(1, 999999),
        players = players,
        startedAt = os.time(),
        endedAt = nil,
        versionHash = 'v1-w7-alpha',
        phase = 'warmup',
        outcome = nil,
        dungeonDefinition = definition,
        rewardsGranted = false,
        eliteCleared = false,
        bossCleared = false,
        extractionCount = 0,
        partySize = #players,
    }
end

--============================================
--  State machine helpers
--============================================

local function canTransitionTo(current: string, next: string): boolean
    local currentOrder = PHASE_ORDER[current]
    local nextOrder = PHASE_ORDER[next]
    if not currentOrder or not nextOrder then
        return false
    end
    return nextOrder == currentOrder + 1
end

local function setPhase(run: any, newPhase: string): (boolean, string?)
    if not canTransitionTo(run.phase, newPhase) then
        return false, string.format('invalid_phase_transition: %s → %s', run.phase, newPhase)
    end

    local oldPhase = run.phase
    run.phase = newPhase

    TelemetryService.emit('dungeon_phase_change', {
        instanceId = run.instanceId,
        dungeonId = run.dungeonId,
        oldPhase = oldPhase,
        newPhase = newPhase,
    })

    return true, nil
end

--============================================
--  Heartbeat tick — advances dungeon timers
--============================================

local function startDungeonTick()
    if dungeonTickConnection then
        return
    end

    if not RunService then
        return
    end

    dungeonTickConnection = RunService.Heartbeat:Connect(function(deltaTime: number)
        local dt = deltaTime

        for instanceId, elapsed in pairs(runElapsed) do
            runElapsed[instanceId] = elapsed + dt
        end

        -- Auto-advance warmup → in_run after 30 seconds
        for instanceId, run in pairs(runs) do
            if run.phase == 'warmup' then
                local elapsed = runElapsed[instanceId] or 0
                if elapsed >= 30 then
                    setPhase(run, 'in_run')
                    runElapsed[instanceId] = 0
                    TelemetryService.emit('dungeon_warmup_complete', {
                        instanceId = instanceId,
                    })
                end
            elseif run.phase == 'in_run' then
                local definition = run.dungeonDefinition
                if definition then
                    local corridorDuration = 120
                    local elapsed = runElapsed[instanceId] or 0
                    if elapsed >= corridorDuration then
                        setPhase(run, 'elite_active')
                        runElapsed[instanceId] = 0
                    end
                end
            end
        end
    end)
end

--============================================
--  Public API
--============================================

function DungeonService.startRun(
    instanceId: string,
    dungeonId: string,
    players: { any }
): (boolean, string?, any?)
    local definition = DungeonDefinitions.getDungeon(dungeonId)
    if not definition then
        TelemetryService.emit('dungeon_start_failed', {
            instanceId = instanceId,
            dungeonId = dungeonId,
            reason = 'unknown_dungeon',
        })
        return false, 'unknown_dungeon', nil
    end

    if runs[instanceId] then
        return false, 'run_already_exists', runs[instanceId]
    end

    -- Validate party size
    if #players < definition.minPartySize or #players > definition.maxPartySize then
        return false, 'invalid_party_size', nil
    end

    local manifest = newRunManifest(instanceId, dungeonId, players)
    runs[instanceId] = manifest
    runElapsed[instanceId] = 0

    -- Start heartbeat tick on first run
    startDungeonTick()

    -- Apply entry corruption boost
    for _, playerState in ipairs(players) do
        local charId = playerState.characterId
        if charId and definition.corruptionRules.entryCorruptionBoost > 0 then
            CorruptionService.gain(
                charId,
                definition.corruptionRules.entryCorruptionBoost,
                'dungeon_entry'
            )
        end
    end

    TelemetryService.emit('dungeon_run_started', {
        instanceId = instanceId,
        dungeonId = dungeonId,
        partySize = #players,
        runSeed = manifest.runSeed,
    })

    return true, nil, manifest
end

function DungeonService.getRun(instanceId: string): any?
    return runs[instanceId]
end

function DungeonService.getAllRuns(): { [string]: any }
    return runs
end

function DungeonService._advancePhase(instanceId: string, targetPhase: string): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end
    if run.phase == targetPhase then
        return true, nil
    end
    local ok, err = setPhase(run, targetPhase :: any)
    return ok, err
end

-- For test context only: force phase without linear constraint
function DungeonService._forcePhase(instanceId: string, targetPhase: string): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end
    local oldPhase = run.phase
    run.phase = targetPhase
    TelemetryService.emit('dungeon_phase_change', {
        instanceId = instanceId,
        fromPhase = oldPhase,
        toPhase = targetPhase,
    })
    return true, nil
end

function DungeonService._getPhase(instanceId: string): string?
    local run = runs[instanceId]
    return run and run.phase
end

-- For test context only: manually tick the dungeon state machine (simulates Heartbeat)
function DungeonService._tick(instanceId: string, elapsedSeconds: number)
    local elapsed = runElapsed[instanceId] or 0
    runElapsed[instanceId] = elapsed + elapsedSeconds

    local run = runs[instanceId]
    if not run then
        return
    end

    if run.phase == 'warmup' and runElapsed[instanceId] >= 30 then
        setPhase(run, 'in_run')
        runElapsed[instanceId] = 0
        TelemetryService.emit('dungeon_warmup_complete', { instanceId = instanceId })
    elseif run.phase == 'in_run' and runElapsed[instanceId] >= 120 then
        setPhase(run, 'elite_active')
        runElapsed[instanceId] = 0
    end
end

--[[ Phase advance APIs ]]

function DungeonService.triggerEliteEncounter(instanceId: string): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end

    if run.phase ~= 'in_run' then
        return false, string.format('wrong_phase: expected in_run, got %s', run.phase)
    end

    local ok, err = setPhase(run, 'elite_active')
    if not ok then
        return false, err
    end

    TelemetryService.emit('dungeon_elite_started', {
        instanceId = instanceId,
        eliteId = run.dungeonDefinition and run.dungeonDefinition.eliteEncounterId or 'unknown',
    })

    return true, nil
end

function DungeonService.completeEliteEncounter(instanceId: string): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end

    if run.phase ~= 'elite_active' then
        return false, string.format('wrong_phase: expected elite_active, got %s', run.phase)
    end

    local definition = run.dungeonDefinition
    local ok, err = setPhase(run, 'elite_cleared')
    if not ok then
        return false, err
    end

    run.eliteCleared = true
    runElapsed[instanceId] = 0

    -- Elite clear grants corruption reduction
    if definition and definition.corruptionRules.eliteClearReduction < 0 then
        for _, playerState in ipairs(run.players) do
            local charId = playerState.characterId
            if charId then
                CorruptionService.lose(
                    charId,
                    math.abs(definition.corruptionRules.eliteClearReduction),
                    'elite_clear'
                )
            end
        end
    end

    -- Auto-open extraction fork (skip elite_cleared intermediate in FSM since it's instant)
    run.phase = 'extraction_open'
    TelemetryService.emit('dungeon_elite_cleared', {
        instanceId = instanceId,
        partySize = run.partySize,
    })

    return true, nil
end

function DungeonService.openBossGate(instanceId: string): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end

    if run.phase ~= 'extraction_open' and run.phase ~= 'elite_cleared' then
        return false, string.format('wrong_phase: expected extraction_open, got %s', run.phase)
    end

    local ok, err = setPhase(run, 'boss_open')
    if not ok then
        return false, err
    end

    runElapsed[instanceId] = 0

    TelemetryService.emit('dungeon_boss_gate_opened', {
        instanceId = instanceId,
        bossId = run.dungeonDefinition and run.dungeonDefinition.bossId or 'unknown',
    })

    return true, nil
end

function DungeonService.completeBossEncounter(instanceId: string): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end

    if run.phase ~= 'boss_open' then
        return false, string.format('wrong_phase: expected boss_open, got %s', run.phase)
    end

    local definition = run.dungeonDefinition
    local ok, err = setPhase(run, 'boss_cleared')
    if not ok then
        return false, err
    end

    run.bossCleared = true
    run.outcome = 'cleared'

    -- Boss clear grants corruption reduction
    if definition and definition.corruptionRules.bossClearReduction < 0 then
        for _, playerState in ipairs(run.players) do
            local charId = playerState.characterId
            if charId then
                CorruptionService.lose(
                    charId,
                    math.abs(definition.corruptionRules.bossClearReduction),
                    'boss_clear'
                )
            end
        end
    end

    TelemetryService.emit('dungeon_boss_cleared', {
        instanceId = instanceId,
        elapsedSeconds = runElapsed[instanceId] or 0,
    })

    -- Auto-open reward resolve (skip boss_cleared intermediate in FSM since it's instant)
    run.phase = 'reward_resolve'
    return true, nil
end

--[[ Player-level events ]]

function DungeonService.onPlayerExtract(instanceId: string, playerId: string): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end

    if run.phase ~= 'extraction_open' then
        return false, string.format('wrong_phase: expected extraction_open, got %s', run.phase)
    end

    for _, playerState in ipairs(run.players) do
        if playerState.playerId == playerId then
            playerState.state = 'extracted'
            playerState.exitedAt = os.time()
            run.extractionCount += 1

            -- Safe extraction grants corruption reduction
            local definition = run.dungeonDefinition
            if definition and definition.corruptionRules.extractionSafeReduction < 0 then
                local charId = playerState.characterId
                if charId then
                    CorruptionService.lose(
                        charId,
                        math.abs(definition.corruptionRules.extractionSafeReduction),
                        'safe_extraction'
                    )
                end
            end

            TelemetryService.emit('dungeon_player_extracted', {
                instanceId = instanceId,
                playerId = playerId,
                extractionCount = run.extractionCount,
            })
            return true, nil
        end
    end

    return false, 'player_not_in_run'
end

function DungeonService.onPlayerDeath(instanceId: string, playerId: string): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end

    for _, playerState in ipairs(run.players) do
        if playerState.playerId == playerId then
            playerState.state = 'dead'

            TelemetryService.emit('dungeon_player_death', {
                instanceId = instanceId,
                playerId = playerId,
                phase = run.phase,
            })
            return true, nil
        end
    end

    return false, 'player_not_in_run'
end

function DungeonService.onPlayerDisconnect(instanceId: string, playerId: string): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end

    for _, playerState in ipairs(run.players) do
        if playerState.playerId == playerId then
            playerState.state = 'disconnected'

            TelemetryService.emit('dungeon_player_disconnect', {
                instanceId = instanceId,
                playerId = playerId,
                phase = run.phase,
            })
            return true, nil
        end
    end

    return false, 'player_not_in_run'
end

--[[ Run outcome ]]

function DungeonService.completeRun(instanceId: string, outcome: string?): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end

    if run.outcome then
        return false, 'run_already_resolved'
    end

    run.outcome = outcome or 'partial'
    run.endedAt = os.time()

    TelemetryService.emit('dungeon_run_completed', {
        instanceId = instanceId,
        outcome = run.outcome,
        eliteCleared = run.eliteCleared,
        bossCleared = run.bossCleared,
        extractionCount = run.extractionCount,
        totalSeconds = run.endedAt - run.startedAt,
    })

    return true, nil
end

function DungeonService.failRun(instanceId: string): (boolean, string?)
    return DungeonService.completeRun(instanceId, 'wiped')
end

function DungeonService.archiveRun(instanceId: string): (boolean, string?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run'
    end

    if run.phase ~= 'reward_resolve' then
        return false, string.format('wrong_phase: expected reward_resolve, got %s', run.phase)
    end

    local ok, err = setPhase(run, 'archived')
    if not ok then
        return false, err
    end

    -- Persist run summary to profile (integration point for W5 persistence)
    local summary = DungeonService.buildRunSummary(instanceId)

    TelemetryService.emit('dungeon_run_archived', {
        instanceId = instanceId,
        outcome = run.outcome,
        summary = summary,
    })

    -- Clean up from memory
    runs[instanceId] = nil
    runElapsed[instanceId] = nil

    return true, nil
end

--[[ Reward application ]]

function DungeonService.applyRewards(instanceId: string): (boolean, string?, any?)
    local run = runs[instanceId]
    if not run then
        return false, 'unknown_run', nil
    end

    if run.rewardsGranted then
        return false, 'rewards_already_granted', nil
    end

    -- Determine reward tier
    local tier: string
    if run.bossCleared then
        tier = 'boss_cleared'
    elseif run.eliteCleared then
        tier = 'elite_cleared'
    else
        tier = 'extraction_only'
    end

    local rewardSet = DungeonDefinitions.getRewardSet(run.dungeonId, tier :: any)
    if not rewardSet then
        return false, 'no_reward_set', nil
    end

    run.rewardsGranted = true
    run.rewardTier = tier
    run.endedAt = os.time()
    -- Only set outcome if not already set by completeRun (preserve explicit wipe/partial outcome)
    if not run.outcome then
        run.outcome = 'cleared'
    end

    TelemetryService.emit('dungeon_rewards_applied', {
        instanceId = instanceId,
        tier = tier,
        chronicleWeight = rewardSet.chronicleWeight,
        traitMaterial = rewardSet.traitMaterial,
        techniqueFragment = rewardSet.techniqueFragment,
    })

    return true, nil, rewardSet
end

function DungeonService.buildRunSummary(instanceId: string): any?
    local run = runs[instanceId]
    if not run then
        return nil
    end

    local alivePlayers: { string } = {}
    local deadPlayers: { string } = {}

    for _, playerState in ipairs(run.players) do
        if playerState.state == 'extracted' then
            table.insert(alivePlayers, playerState.playerId)
        else
            table.insert(deadPlayers, playerState.playerId)
        end
    end

    return {
        manifestId = run.manifestId,
        dungeonId = run.dungeonId,
        outcome = run.outcome,
        rewardTier = run.rewardTier,
        partySize = run.partySize,
        elapsedSeconds = (run.endedAt or os.time()) - run.startedAt,
        eliteCleared = run.eliteCleared,
        bossCleared = run.bossCleared,
        extractionCount = run.extractionCount,
        alivePlayers = alivePlayers,
        deadPlayers = deadPlayers,
        runSeed = run.runSeed,
    }
end

function DungeonService.getRunElapsed(instanceId: string): number
    return runElapsed[instanceId] or 0
end

--[[ Stale run cleanup ]]

function DungeonService.cleanupStaleRuns(): number
    local now = os.time()
    local cleaned = 0

    for instanceId, run in pairs(runs) do
        if run.phase == 'archived' then
            runs[instanceId] = nil
            runElapsed[instanceId] = nil
            cleaned += 1
        elseif run.startedAt and (now - run.startedAt) > STALE_RUN_TTL_SECONDS then
            run.outcome = run.outcome or 'stale_timeout'
            run.endedAt = now

            TelemetryService.emit('dungeon_stale_run_cleaned', {
                instanceId = instanceId,
                startedAt = run.startedAt,
                ageSeconds = now - run.startedAt,
            })

            runs[instanceId] = nil
            runElapsed[instanceId] = nil
            cleaned += 1
        end
    end

    return cleaned
end

--[[ Utility ]]

function DungeonService.getRunPhase(instanceId: string): string?
    local run = runs[instanceId]
    if not run then
        return nil
    end
    return run.phase
end

function DungeonService.getActiveRunCount(): number
    local count = 0
    for instanceId in pairs(runs) do
        if runs[instanceId] then
            count += 1
        end
    end
    return count
end

function DungeonService.clearAll()
    for instanceId in pairs(runs) do
        runs[instanceId] = nil
    end
    table.clear(runElapsed)

    if dungeonTickConnection then
        dungeonTickConnection:Disconnect()
        dungeonTickConnection = nil
    end
end

return DungeonService
