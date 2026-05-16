--[[
    PostureSystem - authoritative posture resource, recovery, and break handling.
    All posture mutations should resolve through the shared posture rules matrix.
]]

local Players = if game then game:GetService('Players') else nil

local CombatConfig
local WeaponConfig
local PostureRules
local CombatTagRules
local CombatTagService
local TelemetryService
local ClassDoctrine

if script then
    CombatConfig = require(script.Parent.Parent.Parent.Shared.Config.CombatConfig)
    WeaponConfig = require(script.Parent.Parent.Parent.Shared.Config.WeaponConfig)
    PostureRules = require(script.Parent.Parent.Parent.Shared.Combat.PostureRules)
    CombatTagRules = require(script.Parent.Parent.Parent.Shared.Combat.CombatTagRules)
    CombatTagService = require(script.Parent.Parent.Combat.CombatTagService)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
    ClassDoctrine = require(script.Parent.Parent.Parent.Shared.Progression.ClassDoctrine)
else
    CombatConfig = require('../../shared/Config/CombatConfig')
    WeaponConfig = require('../../shared/Config/WeaponConfig')
    PostureRules = require('../../shared/Combat/PostureRules')
    CombatTagRules = require('../../shared/Combat/CombatTagRules')
    CombatTagService = require('../Combat/CombatTagService')
    TelemetryService = require('../Services/TelemetryService')
    ClassDoctrine = require('../../shared/Progression/ClassDoctrine')
end

export type PostureState = 'normal' | 'staggered' | 'guardBroken'
export type PostureEventType =
    'gain'
    | 'relief'
    | 'pressure'
    | 'break'
    | 'recovery_start'
    | 'recovery_stop'

export type CharacterPostureState = {
    characterId: string,
    playerId: string,
    posture: number,
    maxPosture: number,
    state: PostureState,
    stateStartTime: number,
    lastMutationTime: number,
    lastRecoveryTick: number,
    postureRecoveryRate: number,
    recoveryLockedUntil: number,
    isRecoveryActive: boolean,
}

export type PostureLogEntry = {
    timestamp: number,
    eventType: PostureEventType,
    reason: string,
    correlationId: string?,
    attackerId: string?,
    defenderId: string,
    before: number,
    delta: number,
    after: number,
    stateBefore: PostureState,
    stateAfter: PostureState,
}

local PostureSystem = {}

local MAX_LOGS = 256
local BASE_RECOVERY_PER_SECOND = 18

local characterStates: { [string]: CharacterPostureState } = {}
local postureLogs: { PostureLogEntry } = {}

local eventCallbacks: { [PostureEventType]: { [string]: (...any) -> () } } = {
    gain = {},
    relief = {},
    pressure = {},
    ['break'] = {},
    recovery_start = {},
    recovery_stop = {},
}

local staggerCallbacks: { [string]: (characterId: string) -> () } = {}
local guardBreakCallbacks: { [string]: (characterId: string) -> () } = {}
local postureRecoveryCallbacks: { [string]: (characterId: string, amount: number) -> () } = {}
local BREAK_EVENT: PostureEventType = 'break'
local RECOVERY_START_EVENT: PostureEventType = 'recovery_start'
local RECOVERY_STOP_EVENT: PostureEventType = 'recovery_stop'

local MAX_POSTURE_PER_ARCHETYPE: { [string]: number } = {
    sword = 100,
    axe = 120,
    hammer = 150,
    spear = 90,
    fist = 80,
    bow = 85,
}

local characterClassIds: { [string]: string } = {}

local function trimLogs()
    while #postureLogs > MAX_LOGS do
        table.remove(postureLogs, 1)
    end
end

local function pushLog(entry: PostureLogEntry)
    table.insert(postureLogs, entry)
    trimLogs()
    TelemetryService.emit('posture_event', entry :: any)
end

local function emitCallbacks(callbacks: { [string]: (...any) -> () }, ...: any)
    for _, callback in pairs(callbacks) do
        callback(...)
    end
end

local function getMaxPosture(weaponId: string?, classId: string?): number
    local weapon = weaponId and WeaponConfig[weaponId] or nil
    local base = 100
    if weapon then
        base = MAX_POSTURE_PER_ARCHETYPE[weapon.archetype] or 100
    end
    if classId then
        base = math.floor(base * ClassDoctrine.getPostureStabilityMult(classId))
    end
    return base
end

local function classifyEventType(reason: string, delta: number): PostureEventType
    if reason == 'clean_evade' or reason == 'stagger_recovery' or reason == 'passive_recovery' then
        return 'relief'
    end
    if delta > 0 then
        return 'gain'
    end
    return 'pressure'
end

local function stopRecovery(
    state: CharacterPostureState,
    now: number,
    reason: string,
    correlationId: string?
)
    if not state.isRecoveryActive then
        return
    end

    state.isRecoveryActive = false
    pushLog({
        timestamp = now,
        eventType = 'recovery_stop',
        reason = reason,
        correlationId = correlationId,
        attackerId = nil,
        defenderId = state.characterId,
        before = state.posture,
        delta = 0,
        after = state.posture,
        stateBefore = state.state,
        stateAfter = state.state,
    })
    emitCallbacks(eventCallbacks[RECOVERY_STOP_EVENT], state.characterId, reason)
end

local function startRecovery(
    state: CharacterPostureState,
    now: number,
    reason: string,
    correlationId: string?
)
    if state.isRecoveryActive then
        return
    end

    state.isRecoveryActive = true
    state.lastRecoveryTick = now
    pushLog({
        timestamp = now,
        eventType = 'recovery_start',
        reason = reason,
        correlationId = correlationId,
        attackerId = nil,
        defenderId = state.characterId,
        before = state.posture,
        delta = 0,
        after = state.posture,
        stateBefore = state.state,
        stateAfter = state.state,
    })
    emitCallbacks(eventCallbacks[RECOVERY_START_EVENT], state.characterId, reason)
end

local function mutateState(
    state: CharacterPostureState,
    delta: number,
    now: number,
    reason: string,
    correlationId: string?,
    attackerId: string?
): PostureLogEntry?
    if delta == 0 then
        return nil
    end

    local before = state.posture
    local stateBefore = state.state
    state.posture = math.clamp(before + delta, 0, state.maxPosture)
    state.lastMutationTime = now

    if delta < 0 then
        stopRecovery(state, now, reason, correlationId)
    end

    local entry: PostureLogEntry = {
        timestamp = now,
        eventType = classifyEventType(reason, delta),
        reason = reason,
        correlationId = correlationId,
        attackerId = attackerId,
        defenderId = state.characterId,
        before = before,
        delta = state.posture - before,
        after = state.posture,
        stateBefore = stateBefore,
        stateAfter = state.state,
    }

    pushLog(entry)
    emitCallbacks(eventCallbacks[entry.eventType], state.characterId, entry)

    TelemetryService.emitPostureEvent(
        state.characterId,
        entry.eventType,
        entry.before,
        entry.after,
        entry.delta,
        entry.correlationId
    )

    if entry.delta > 0 then
        emitCallbacks(postureRecoveryCallbacks :: any, state.characterId, entry.delta)
    end

    return entry
end

local function transitionBreakState(
    state: CharacterPostureState,
    now: number,
    desiredState: string?
): (boolean, boolean)
    local triggeredStagger = false
    local triggeredGuardBreak = false

    if desiredState == 'guard_break' then
        desiredState = 'guardBroken'
    end

    local shouldGuardBreak = desiredState == 'guardBroken'
    local shouldStagger = desiredState == 'staggered'

    if state.posture <= 0 then
        if state.state == 'staggered' or shouldGuardBreak then
            shouldGuardBreak = true
            shouldStagger = false
        elseif state.state == 'normal' then
            shouldStagger = true
        end
    end

    local currentState = state.state

    if shouldGuardBreak then
        if currentState ~= 'guardBroken' then
            state.state = 'guardBroken'
            state.stateStartTime = now
            state.recoveryLockedUntil =
                math.max(state.recoveryLockedUntil, now + CombatConfig.guardBreak.duration)
            triggeredGuardBreak = true
            emitCallbacks(guardBreakCallbacks :: any, state.characterId)
        end
    elseif shouldStagger then
        if currentState == 'normal' then
            state.state = 'staggered'
            state.stateStartTime = now
            state.recoveryLockedUntil =
                math.max(state.recoveryLockedUntil, now + CombatConfig.stagger.duration)
            triggeredStagger = true
            emitCallbacks(staggerCallbacks :: any, state.characterId)
        end
    elseif desiredState == 'normal' and currentState ~= 'normal' and state.posture > 0 then
        state.state = 'normal'
        state.stateStartTime = now
    end

    return triggeredStagger, triggeredGuardBreak
end

function PostureSystem.getOrCreateState(
    characterId: string,
    playerId: string,
    weaponId: string?,
    classId: string?
): CharacterPostureState
    if characterStates[characterId] then
        return characterStates[characterId]
    end

    if classId then
        characterClassIds[characterId] = classId
    end
    local resolvedClassId = classId or characterClassIds[characterId]
    local maxPosture = getMaxPosture(weaponId, resolvedClassId)
    local agilityMult = ClassDoctrine.getRecoveryAgilityMult(resolvedClassId or 'vanguard')
    local state: CharacterPostureState = {
        characterId = characterId,
        playerId = playerId,
        posture = maxPosture,
        maxPosture = maxPosture,
        state = 'normal',
        stateStartTime = 0,
        lastMutationTime = 0,
        lastRecoveryTick = 0,
        postureRecoveryRate = BASE_RECOVERY_PER_SECOND * agilityMult,
        recoveryLockedUntil = 0,
        isRecoveryActive = false,
    }

    characterStates[characterId] = state
    return state
end

function PostureSystem.getState(characterId: string): CharacterPostureState?
    return characterStates[characterId]
end

function PostureSystem.getRecentLogs(): { PostureLogEntry }
    return postureLogs
end

function PostureSystem.resolveEvent(
    defenderId: string,
    attackerId: string?,
    weaponId: string?,
    eventName: string,
    context: { correlationId: string? }?
): {
    defenderDelta: number,
    attackerDelta: number,
    triggeredStagger: boolean,
    triggeredGuardBreak: boolean,
    defenderState: PostureState,
    attackerState: PostureState?,
    logLabel: string,
}
    local now = os.clock()
    local correlationId = if context then context.correlationId else nil
    local defenderState = PostureSystem.getOrCreateState(defenderId, defenderId, weaponId)
    local attackerState = if attackerId
        then PostureSystem.getOrCreateState(attackerId, attackerId, weaponId)
        else nil

    local resolution = PostureRules.resolve(
        eventName,
        defenderState.maxPosture,
        if attackerState then attackerState.maxPosture else nil
    )

    if attackerState and resolution.attackerDelta ~= 0 then
        mutateState(
            attackerState,
            resolution.attackerDelta,
            now,
            resolution.logLabel,
            correlationId,
            defenderId
        )
        attackerState.recoveryLockedUntil =
            math.max(attackerState.recoveryLockedUntil, now + resolution.recoveryLock)
    end

    local defenderEntry = mutateState(
        defenderState,
        resolution.defenderDelta,
        now,
        resolution.logLabel,
        correlationId,
        attackerId
    )
    defenderState.recoveryLockedUntil =
        math.max(defenderState.recoveryLockedUntil, now + resolution.recoveryLock)

    local stateBeforeBreak = defenderState.state
    local triggeredStagger, triggeredGuardBreak =
        transitionBreakState(defenderState, now, resolution.resultingState)

    if defenderEntry then
        defenderEntry.stateAfter = defenderState.state
    end

    if triggeredStagger or triggeredGuardBreak then
        pushLog({
            timestamp = now,
            eventType = 'break',
            reason = if triggeredGuardBreak then 'guard_break' else 'stagger',
            correlationId = correlationId,
            attackerId = attackerId,
            defenderId = defenderId,
            before = defenderState.posture,
            delta = 0,
            after = defenderState.posture,
            stateBefore = stateBeforeBreak,
            stateAfter = defenderState.state,
        })
        emitCallbacks(eventCallbacks[BREAK_EVENT], defenderId, defenderState.state)
    end

    return {
        defenderDelta = resolution.defenderDelta,
        attackerDelta = resolution.attackerDelta,
        triggeredStagger = triggeredStagger,
        triggeredGuardBreak = triggeredGuardBreak,
        defenderState = defenderState.state,
        attackerState = if attackerState then attackerState.state else nil,
        logLabel = resolution.logLabel,
    }
end

function PostureSystem.applyPostureDamage(
    characterId: string,
    amount: number,
    _ignoreArmor: boolean?,
    context: { correlationId: string? }?
): {
    actualDamage: number,
    triggeredStagger: boolean,
    triggeredGuardBreak: boolean,
}
    local state = characterStates[characterId]
    if not state then
        return { actualDamage = 0, triggeredStagger = false, triggeredGuardBreak = false }
    end

    local before = state.posture
    local now = os.clock()
    mutateState(
        state,
        -math.abs(amount),
        now,
        'direct_posture_damage',
        if context then context.correlationId else nil,
        nil
    )
    local triggeredStagger, triggeredGuardBreak = transitionBreakState(state, now, nil)

    return {
        actualDamage = before - state.posture,
        triggeredStagger = triggeredStagger,
        triggeredGuardBreak = triggeredGuardBreak,
    }
end

function PostureSystem.getPosturePercent(characterId: string): number
    local state = characterStates[characterId]
    if not state then
        return 1
    end
    return state.posture / state.maxPosture
end

function PostureSystem.getPostureState(characterId: string): PostureState?
    local state = characterStates[characterId]
    if not state then
        return 'normal'
    end
    return state.state
end

function PostureSystem.update(now: number?, deltaTime: number?)
    local timestamp = now or os.clock()
    local dt = deltaTime or (1 / 60)

    for _, state in pairs(characterStates) do
        if state.state == 'staggered' then
            local classId = characterClassIds[state.characterId]
            local staggerResistMult =
                ClassDoctrine.getStaggerDurationMultiplier(classId or 'vanguard')
            local effectiveDuration = CombatConfig.stagger.duration * staggerResistMult
            if timestamp - state.stateStartTime >= effectiveDuration then
                PostureSystem.resolveEvent(
                    state.characterId,
                    nil,
                    nil,
                    'stagger_recovery',
                    { correlationId = 'posture-stagger-recovery' }
                )
                state.state = 'normal'
                state.stateStartTime = timestamp
            end
            continue
        end

        if state.state == 'guardBroken' then
            if timestamp - state.stateStartTime >= CombatConfig.guardBreak.duration then
                state.state = 'normal'
                state.stateStartTime = timestamp
                state.posture = math.max(state.posture, math.floor(state.maxPosture * 0.5))
            end
            continue
        end

        local combatTagged = CombatTagService.isTagged(state.characterId, timestamp)
        local tagPenalty = if combatTagged then CombatTagRules.postureRecoveryPenalty else 1
        local regenDelay = CombatConfig.stamina.regenDelay / math.max(tagPenalty, 0.01)
        local canRecover = timestamp >= state.recoveryLockedUntil
            and timestamp - state.lastMutationTime >= regenDelay

        if not canRecover then
            stopRecovery(state, timestamp, 'recovery_gated', nil)
            continue
        end

        startRecovery(
            state,
            timestamp,
            combatTagged and 'combat_tag_penalty' or 'natural_recovery',
            nil
        )

        if state.posture >= state.maxPosture then
            stopRecovery(state, timestamp, 'recovery_capped', nil)
            continue
        end

        local previous = state.posture
        local amount = state.postureRecoveryRate * dt * tagPenalty
        state.posture = math.min(state.maxPosture, state.posture + amount)
        state.lastRecoveryTick = timestamp

        local actualRecovery = state.posture - previous
        if actualRecovery > 0 then
            pushLog({
                timestamp = timestamp,
                eventType = 'relief',
                reason = combatTagged and 'combat_tag_recovery' or 'passive_recovery',
                correlationId = nil,
                attackerId = nil,
                defenderId = state.characterId,
                before = previous,
                delta = actualRecovery,
                after = state.posture,
                stateBefore = state.state,
                stateAfter = state.state,
            })
            emitCallbacks(postureRecoveryCallbacks :: any, state.characterId, actualRecovery)
        end

        if state.posture >= state.maxPosture then
            stopRecovery(state, timestamp, 'recovery_complete', nil)
        end
    end
end

function PostureSystem.refundPosture(
    characterId: string,
    amount: number,
    context: { correlationId: string? }?
)
    local state = characterStates[characterId]
    if not state then
        return
    end

    mutateState(
        state,
        math.abs(amount),
        os.clock(),
        'legacy_refund',
        if context then context.correlationId else nil,
        nil
    )
end

function PostureSystem.applyPosturePenalty(
    characterId: string,
    amount: number,
    context: { correlationId: string? }?
)
    local state = characterStates[characterId]
    if not state then
        return
    end

    local now = os.clock()
    mutateState(
        state,
        -math.abs(amount),
        now,
        'legacy_penalty',
        if context then context.correlationId else nil,
        nil
    )
    transitionBreakState(state, now, nil)
end

function PostureSystem.forceRecover(
    characterId: string,
    postureFloorPercent: number?,
    reason: string?
): boolean
    local state = characterStates[characterId]
    if not state then
        return false
    end

    local now = os.clock()
    local before = state.posture
    local previousState = state.state
    local floorPercent = postureFloorPercent or 0.35
    state.posture = math.max(state.posture, math.floor(state.maxPosture * floorPercent))
    state.state = 'normal'
    state.stateStartTime = now
    state.recoveryLockedUntil = now + 0.2

    pushLog({
        timestamp = now,
        eventType = 'relief',
        reason = reason or 'forced_recover',
        correlationId = nil,
        attackerId = nil,
        defenderId = characterId,
        before = before,
        delta = state.posture - before,
        after = state.posture,
        stateBefore = previousState,
        stateAfter = state.state,
    })

    return true
end

function PostureSystem.canAct(characterId: string): boolean
    local state = characterStates[characterId]
    if not state then
        return true
    end

    if state.state == 'staggered' then
        return CombatConfig.stagger.canAct
    end

    if state.state == 'guardBroken' then
        return CombatConfig.guardBreak.canAct
    end

    return true
end

function PostureSystem.onStagger(callback: (characterId: string) -> ())
    staggerCallbacks[tostring(callback)] = callback
end

function PostureSystem.onGuardBreak(callback: (characterId: string) -> ())
    guardBreakCallbacks[tostring(callback)] = callback
end

function PostureSystem.onPostureRecovery(callback: (characterId: string, amount: number) -> ())
    postureRecoveryCallbacks[tostring(callback)] = callback
end

function PostureSystem.onEvent(eventType: PostureEventType, callback: (...any) -> ())
    eventCallbacks[eventType][tostring(callback)] = callback
end

function PostureSystem.clearState(characterId: string)
    characterStates[characterId] = nil
end

function PostureSystem.getAllStates(): { [string]: CharacterPostureState }
    return characterStates
end

function PostureSystem.clearAll()
    table.clear(characterStates)
    table.clear(postureLogs)
end

function PostureSystem.setCharacterClassId(characterId: string, classId: string)
    characterClassIds[characterId] = classId
end

function PostureSystem.getCharacterClassId(characterId: string): string?
    return characterClassIds[characterId]
end

if Players then
    Players.PlayerRemoving:Connect(function(player)
        local character = player.Character
        if character then
            PostureSystem.clearState(character.Name)
        end
    end)
end

return PostureSystem
