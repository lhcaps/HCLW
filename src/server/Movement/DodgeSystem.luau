--[[
    DodgeSystem - authoritative dodge subsystem bridging combat and movement.
]]
-- selene: allow(incorrect_standard_library_use)

local Players = if game then game:GetService('Players') else nil

local MovementConfig
local WeaponConfig
local LocomotionStateMachine
local PostureSystem
local TelemetryService
local ClassDoctrine

if script then
    MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)
    WeaponConfig = require(script.Parent.Parent.Parent.Shared.Config.WeaponConfig)
    LocomotionStateMachine = require(script.Parent.LocomotionStateMachine)
    PostureSystem = require(script.Parent.Parent.Systems.PostureSystem)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
    ClassDoctrine = require(script.Parent.Parent.Parent.Shared.Progression.ClassDoctrine)
else
    MovementConfig = require('../../shared/Config/MovementConfig')
    WeaponConfig = require('../../shared/Config/WeaponConfig')
    LocomotionStateMachine = require('./LocomotionStateMachine')
    PostureSystem = require('../Systems/PostureSystem')
    TelemetryService = require('../Services/TelemetryService')
    ClassDoctrine = require('../../shared/Progression/ClassDoctrine')
end

export type DodgeState = 'idle' | 'startup' | 'iframe' | 'travel' | 'recovery' | 'cooldown'
export type DodgeType = 'light' | 'heavy'

export type CharacterDodgeState = {
    characterId: string,
    playerId: string,
    state: DodgeState,
    stateStartTime: number,
    dodgeType: DodgeType,
    direction: Vector3,
    isInIFrame: boolean,
    cooldownEndTime: number,
    cooldownDuration: number,
    staminaSpent: number,
    sourceNode: string,
    cancelTokens: number,
    cancelTokenRegenAt: number,
    feintWindowExpiresAt: number,
    attemptWindowStart: number,
    attemptCount: number,
    lastRejectedReason: string?,
}

local DodgeSystem = {}
local DEFAULT_DIRECTION = if Vector3 then Vector3.new(0, 0, -1) else { X = 0, Y = 0, Z = -1 }

local characterStates: { [string]: CharacterDodgeState } = {}
local characterClassIds: { [string]: string } = {}

local stateChangedCallbacks: { [string]: (characterId: string, state: DodgeState) -> () } = {}
local dodgeStartCallbacks: { [string]: (characterId: string, dodgeType: DodgeType) -> () } = {}
local cancelStartCallbacks: { [string]: (characterId: string, dodgeType: DodgeType, fromState: string) -> () } =
    {}
local cancelRejectedCallbacks: { [string]: (characterId: string, reason: string) -> () } = {}
local iFrameStartCallbacks: { [string]: (characterId: string) -> () } = {}
local iFrameEndCallbacks: { [string]: (characterId: string) -> () } = {}

local function getOrCreateStateRecord(characterId: string, playerId: string): CharacterDodgeState
    local state = characterStates[characterId]
    if state then
        return state
    end

    state = {
        characterId = characterId,
        playerId = playerId,
        state = 'idle',
        stateStartTime = 0,
        dodgeType = 'light',
        direction = DEFAULT_DIRECTION :: any,
        isInIFrame = false,
        cooldownEndTime = 0,
        cooldownDuration = MovementConfig.dodge.cooldown,
        staminaSpent = 0,
        sourceNode = 'Neutral',
        cancelTokens = MovementConfig.dodge.cancelTokenMax,
        cancelTokenRegenAt = 0,
        feintWindowExpiresAt = 0,
        attemptWindowStart = 0,
        attemptCount = 0,
        lastRejectedReason = nil,
    }

    characterStates[characterId] = state
    return state
end

local function emitStateChanged(characterId: string, state: DodgeState)
    for _, callback in pairs(stateChangedCallbacks) do
        callback(characterId, state)
    end
end

local function setState(state: CharacterDodgeState, nextState: DodgeState)
    state.state = nextState
    state.stateStartTime = os.clock()
    state.isInIFrame = nextState == 'iframe'
    emitStateChanged(state.characterId, nextState)

    if nextState == 'iframe' then
        for _, callback in pairs(iFrameStartCallbacks) do
            callback(state.characterId)
        end
    elseif nextState == 'travel' then
        for _, callback in pairs(iFrameEndCallbacks) do
            callback(state.characterId)
        end
    end
end

local function refreshRateLimit(state: CharacterDodgeState, now: number): boolean
    if now - state.attemptWindowStart > MovementConfig.dodge.rateLimitWindow then
        state.attemptWindowStart = now
        state.attemptCount = 0
    end

    state.attemptCount += 1
    return state.attemptCount <= MovementConfig.dodge.maxAttemptsPerWindow
end

local function canUsePostureLockedState(characterId: string): string?
    local postureState = PostureSystem.getPostureState(characterId)
    if postureState == 'guardBroken' then
        return 'cancel_blocked_guard_break'
    end
    if postureState == 'staggered' then
        return 'cancel_blocked_hard_stun'
    end
    return nil
end

local function getCooldownPenalty(sourceNode: string, weaponId: string?): number
    if sourceNode ~= 'Recovery' and sourceNode ~= 'LateRecovery' and sourceNode ~= 'Feint' then
        return 0
    end

    local weapon = weaponId and WeaponConfig[weaponId] or nil
    if weapon and weapon.dodgeCancel then
        return weapon.dodgeCancel.cooldownPenalty
    end
    return 0
end

local function consumeCancelToken(state: CharacterDodgeState, now: number)
    state.cancelTokens = math.max(0, state.cancelTokens - 1)
    state.cancelTokenRegenAt = now + MovementConfig.dodge.cancelTokenRegenDelay
end

local function getStartupDuration(state: CharacterDodgeState): number
    if state.sourceNode == 'Feint' then
        return MovementConfig.dodge.feintStartup
    end

    return MovementConfig.dodge.startup
end

function DodgeSystem.getOrCreateState(characterId: string, playerId: string): CharacterDodgeState
    return getOrCreateStateRecord(characterId, playerId)
end

function DodgeSystem.getState(characterId: string): CharacterDodgeState?
    return characterStates[characterId]
end

function DodgeSystem.getStaminaCost(dodgeType: DodgeType, classId: string?): number
    local base = if dodgeType == 'light'
        then MovementConfig.dodge.staminaCost
        else MovementConfig.dodge.staminaCostHeavy
    local burdenMult = ClassDoctrine.getDodgeBurdenMult(classId or 'vanguard')
    return math.floor(base * burdenMult)
end

function DodgeSystem.getClassBurdenMult(classId: string?): number
    return ClassDoctrine.getDodgeBurdenMult(classId or 'vanguard')
end

function DodgeSystem.getCancelStaminaCost(
    source: 'attack' | 'parry' | 'block' | 'feint',
    dodgeType: DodgeType,
    weaponId: string,
    characterId: string?
): number
    local baseCost =
        DodgeSystem.getStaminaCost(dodgeType, characterId and characterClassIds[characterId])
    local weapon = WeaponConfig[weaponId]

    if source == 'attack' and weapon and weapon.dodgeCancel then
        return baseCost + weapon.dodgeCancel.extraStaminaCost
    end
    if source == 'parry' then
        return baseCost + 8
    end
    if source == 'block' then
        return baseCost + 12
    end
    if source == 'feint' then
        return baseCost + 4
    end

    return baseCost
end

function DodgeSystem.setCharacterClassId(characterId: string, classId: string)
    characterClassIds[characterId] = classId
end

function DodgeSystem.registerFeintWindow(characterId: string, playerId: string?)
    local state = getOrCreateStateRecord(characterId, playerId or characterId)
    state.feintWindowExpiresAt = os.clock() + MovementConfig.dodge.feintFollowWindow
end

function DodgeSystem.canStartDodge(
    characterId: string,
    sourceNode: string?,
    playerId: string?
): (boolean, string?)
    local state = getOrCreateStateRecord(characterId, playerId or characterId)
    local now = os.clock()
    local source = sourceNode or 'Neutral'

    if state.state == 'recovery' then
        return false, 'cancel_blocked_dodge_recovery'
    end

    if state.state ~= 'idle' then
        return false, 'illegal_source_state'
    end

    if now < state.cooldownEndTime then
        return false, 'cooldown'
    end

    local postureReason = canUsePostureLockedState(characterId)
    if postureReason then
        return false, postureReason
    end

    local locomotionState = LocomotionStateMachine.getCurrentState(characterId)
    if locomotionState == 'stunned' or locomotionState == 'landRecovery' then
        return false, 'illegal_source_state'
    end

    if not refreshRateLimit(state, now) then
        return false, 'rate_limited'
    end

    if source ~= 'Neutral' then
        if state.cancelTokens <= 0 then
            return false, 'cancel_token_spent'
        end

        if source == 'Feint' and now > state.feintWindowExpiresAt then
            return false, 'cancel_illegal_path'
        end
    end

    return true, nil
end

function DodgeSystem.startDodge(
    characterId: string,
    playerId: string,
    dodgeType: DodgeType,
    direction: Vector3,
    context: { sourceNode: string?, weaponId: string? }?
): { valid: boolean, reason: string? }
    local sourceNode = if context and context.sourceNode then context.sourceNode else 'Neutral'
    local valid, reason = DodgeSystem.canStartDodge(characterId, sourceNode, playerId)
    local state = getOrCreateStateRecord(characterId, playerId)
    if not valid then
        state.lastRejectedReason = reason
        for _, callback in pairs(cancelRejectedCallbacks) do
            callback(characterId, reason or 'illegal_source_state')
        end
        TelemetryService.emit('dodge_rejected', {
            characterId = characterId,
            reason = reason,
            sourceNode = sourceNode,
        })
        return { valid = false, reason = reason }
    end

    local now = os.clock()
    state.dodgeType = dodgeType
    state.direction = direction
    state.staminaSpent = DodgeSystem.getStaminaCost(dodgeType, characterClassIds[characterId])
    state.sourceNode = sourceNode
    state.lastRejectedReason = nil
    state.cooldownDuration = MovementConfig.dodge.cooldown
        + getCooldownPenalty(sourceNode, context and context.weaponId or nil)

    if sourceNode ~= 'Neutral' then
        consumeCancelToken(state, now)
        for _, callback in pairs(cancelStartCallbacks) do
            callback(characterId, dodgeType, sourceNode)
        end
    else
        for _, callback in pairs(dodgeStartCallbacks) do
            callback(characterId, dodgeType)
        end
    end

    setState(state, 'startup')
    TelemetryService.emit('dodge_started', {
        characterId = characterId,
        sourceNode = sourceNode,
        dodgeType = dodgeType,
    })
    return { valid = true, reason = nil }
end

function DodgeSystem.startCancelDodge(
    characterId: string,
    playerId: string,
    dodgeType: DodgeType,
    direction: Vector3,
    sourceNode: string,
    weaponId: string?
): { valid: boolean, reason: string? }
    return DodgeSystem.startDodge(characterId, playerId, dodgeType, direction, {
        sourceNode = sourceNode,
        weaponId = weaponId,
    })
end

function DodgeSystem.update(now: number?)
    local timestamp = now or os.clock()

    for characterId, state in pairs(characterStates) do
        if
            state.cancelTokens < MovementConfig.dodge.cancelTokenMax
            and state.state == 'idle'
            and timestamp >= state.cancelTokenRegenAt
        then
            state.cancelTokens = MovementConfig.dodge.cancelTokenMax
        end

        local elapsed = timestamp - state.stateStartTime

        if state.state == 'startup' and elapsed >= getStartupDuration(state) then
            setState(state, 'iframe')
            LocomotionStateMachine.onDodgeStateChanged(characterId, 'iframe')
        elseif state.state == 'iframe' and elapsed >= MovementConfig.dodge.iFrameWindow then
            setState(state, 'travel')
            LocomotionStateMachine.onDodgeStateChanged(characterId, 'travel')
        elseif state.state == 'travel' and elapsed >= MovementConfig.dodge.travel then
            setState(state, 'recovery')
            LocomotionStateMachine.onDodgeStateChanged(characterId, 'recovery')
        elseif state.state == 'recovery' and elapsed >= MovementConfig.dodge.recovery then
            setState(state, 'cooldown')
            state.cooldownEndTime = timestamp + state.cooldownDuration
            LocomotionStateMachine.onDodgeStateChanged(characterId, 'cooldown')
        elseif state.state == 'cooldown' and timestamp >= state.cooldownEndTime then
            setState(state, 'idle')
            state.sourceNode = 'Neutral'
            state.feintWindowExpiresAt = 0
            LocomotionStateMachine.onDodgeStateChanged(characterId, 'idle')
        end
    end
end

function DodgeSystem.isInIFrame(characterId: string): boolean
    local state = characterStates[characterId]
    return state ~= nil and state.isInIFrame
end

function DodgeSystem.canBeHit(characterId: string): boolean
    local state = characterStates[characterId]
    if not state then
        return true
    end

    return not state.isInIFrame
end

function DodgeSystem.getRecoveryProgress(characterId: string): number
    local state = characterStates[characterId]
    if not state or state.state ~= 'recovery' then
        return 0
    end

    return math.min(1, (os.clock() - state.stateStartTime) / MovementConfig.dodge.recovery)
end

function DodgeSystem.getDirection(characterId: string): Vector3?
    local state = characterStates[characterId]
    if not state then
        return nil
    end
    return state.direction
end

function DodgeSystem.getDebugInfo(characterId: string): { [string]: any }?
    local state = characterStates[characterId]
    if not state then
        return nil
    end

    return {
        state = state.state,
        sourceNode = state.sourceNode,
        cooldownEndTime = state.cooldownEndTime,
        cooldownRemaining = math.max(0, state.cooldownEndTime - os.clock()),
        cancelTokens = state.cancelTokens,
        feintWindowExpiresAt = state.feintWindowExpiresAt,
        lastRejectedReason = state.lastRejectedReason,
    }
end

function DodgeSystem.clearState(characterId: string)
    characterStates[characterId] = nil
end

function DodgeSystem.clearAll()
    table.clear(characterStates)
end

function DodgeSystem.onStateChanged(callback: (characterId: string, state: DodgeState) -> ())
    stateChangedCallbacks[tostring(callback)] = callback
end

function DodgeSystem.onDodgeStart(callback: (characterId: string, dodgeType: DodgeType) -> ())
    dodgeStartCallbacks[tostring(callback)] = callback
end

function DodgeSystem.onCancelStart(callback: (
    characterId: string,
    dodgeType: DodgeType,
    fromState: string
) -> ())
    cancelStartCallbacks[tostring(callback)] = callback
end

function DodgeSystem.onCancelRejected(callback: (characterId: string, reason: string) -> ())
    cancelRejectedCallbacks[tostring(callback)] = callback
end

function DodgeSystem.onIFrameStart(callback: (characterId: string) -> ())
    iFrameStartCallbacks[tostring(callback)] = callback
end

function DodgeSystem.onIFrameEnd(callback: (characterId: string) -> ())
    iFrameEndCallbacks[tostring(callback)] = callback
end

if Players then
    Players.PlayerRemoving:Connect(function(player)
        local character = player.Character
        if character then
            DodgeSystem.clearState(character.Name)
        end
    end)
end

return DodgeSystem
