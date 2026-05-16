--[[
    LocomotionStateMachine - authoritative grounded locomotion model.
    Keeps grounded movement separate from dodge/traversal while honoring combat locks.
]]
-- selene: allow(incorrect_standard_library_use)

local Players = if game then game:GetService('Players') else nil

local MovementConfig
local MovementTypes
local StaminaSystem
local PostureSystem
local CombatTagService
local TelemetryService

if script then
    MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)
    MovementTypes = require(script.Parent.Parent.Parent.Shared.Types.MovementTypes)
    StaminaSystem = require(script.Parent.Parent.Systems.StaminaSystem)
    PostureSystem = require(script.Parent.Parent.Systems.PostureSystem)
    CombatTagService = require(script.Parent.Parent.Combat.CombatTagService)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
else
    MovementConfig = require('../../shared/Config/MovementConfig')
    MovementTypes = require('../../shared/Types/MovementTypes')
    StaminaSystem = require('../Systems/StaminaSystem')
    PostureSystem = require('../Systems/PostureSystem')
    CombatTagService = require('../Combat/CombatTagService')
    TelemetryService = require('../Services/TelemetryService')
end

export type CharacterLocomotionState = MovementTypes.CharacterLocomotionState
export type TransitionResult = MovementTypes.TransitionResult
export type LocomotionState = MovementTypes.LocomotionState

type RejectionLog = {
    characterId: string,
    fromState: string,
    toState: string,
    reason: string,
    timestamp: number,
}

local LocomotionStateMachine = {}

local MAX_REJECTION_LOGS = 128

local characterStates: { [string]: CharacterLocomotionState } = {}
local externalCanAct: { [string]: boolean } = {}
local rejectionLogs: { RejectionLog } = {}

local stateChangeCallbacks: {
    [string]: (
        characterId: string,
        from: LocomotionState,
        to: LocomotionState,
        reason: string?
    ) -> (),
} =
    {}
local rejectionCallbacks: { [string]: (characterId: string, reason: string) -> () } = {}
local sprintStartCallbacks: { [string]: (characterId: string) -> () } = {}
local sprintEndCallbacks: { [string]: (characterId: string) -> () } = {}
local stunnedCallbacks: { [string]: (characterId: string) -> () } = {}
local landRecoveryCallbacks: { [string]: (characterId: string, duration: number) -> () } = {}

local function getDirectionMagnitude(direction: any): number
    if not direction then
        return 0
    end
    if direction.Magnitude then
        return direction.Magnitude
    end

    local x = direction.X or 0
    local y = direction.Y or 0
    local z = direction.Z or 0
    return math.sqrt(x * x + y * y + z * z)
end

local function normalizeDirection(direction: any)
    local magnitude = getDirectionMagnitude(direction)
    if magnitude <= 0 then
        return nil
    end

    if direction.Unit then
        return direction.Unit
    end

    local x = (direction.X or 0) / magnitude
    local y = (direction.Y or 0) / magnitude
    local z = (direction.Z or 0) / magnitude

    if Vector3 then
        return Vector3.new(x, y, z)
    end

    return {
        X = x,
        Y = y,
        Z = z,
    }
end

local LEGAL_TRANSITIONS: { [LocomotionState]: { [LocomotionState]: boolean } } = {
    idle = {
        walk = true,
        strafe = true,
        crouch = true,
        jumpSquat = true,
        slide = true,
        stunned = true,
    },
    walk = {
        idle = true,
        sprint = true,
        strafe = true,
        crouch = true,
        jumpSquat = true,
        slide = true,
        stunned = true,
    },
    sprint = {
        walk = true,
        crouch = true,
        idle = true,
        jumpSquat = true,
        slide = true,
        stunned = true,
    },
    strafe = {
        idle = true,
        walk = true,
        crouch = true,
        jumpSquat = true,
        stunned = true,
    },
    crouch = {
        idle = true,
        walk = true,
        sprint = true,
        jumpSquat = true,
        stunned = true,
    },
    jumpSquat = {
        airborne = true,
        stunned = true,
    },
    airborne = {
        airDash = true,
        landRecovery = true,
        stunned = true,
    },
    airDash = {
        airborne = true,
        landRecovery = true,
        stunned = true,
    },
    landRecovery = {
        idle = true,
        walk = true,
        strafe = true,
        crouch = true,
        stunned = true,
    },
    slide = {
        airborne = true,
        idle = true,
        walk = true,
        stunned = true,
    },
    stunned = {
        idle = true,
    },
}

local function trimLogs()
    while #rejectionLogs > MAX_REJECTION_LOGS do
        table.remove(rejectionLogs, 1)
    end
end

local function pushRejectedLog(
    characterId: string,
    fromState: string,
    toState: string,
    reason: string
)
    local entry = {
        characterId = characterId,
        fromState = fromState,
        toState = toState,
        reason = reason,
        timestamp = os.clock(),
    }
    table.insert(rejectionLogs, entry)
    trimLogs()
    TelemetryService.emit('movement_transition_rejected', entry)

    for _, callback in pairs(rejectionCallbacks) do
        callback(characterId, reason)
    end
end

local function emitStateChange(
    characterId: string,
    fromState: LocomotionState,
    toState: LocomotionState,
    reason: string?
)
    for _, callback in pairs(stateChangeCallbacks) do
        callback(characterId, fromState, toState, reason)
    end
end

local function getOrCreateStateRecord(
    characterId: string,
    playerId: string
): CharacterLocomotionState
    local state = characterStates[characterId]
    if state then
        return state
    end

    state = {
        characterId = characterId,
        playerId = playerId,
        state = 'idle',
        stateStartTime = os.clock(),
        lastTransitionAt = os.clock(),
        lastTransitionReason = 'spawn',
        lastRejectedReason = nil,
        lastRejectedAt = nil,
        isSprinting = false,
        sprintStartTime = nil,
        landRecoveryDuration = nil,
        slideDuration = nil,
        slideDirection = nil,
        airDashDirection = nil,
        airDashCharges = MovementConfig.airDash.availablePerAirborne,
        isCrouching = false,
        isHidden = false,
        isStrafeLocked = false,
        strafeDirection = nil,
        isCombatTagged = false,
    }

    characterStates[characterId] = state
    externalCanAct[characterId] = true
    return state
end

local function canAct(characterId: string): boolean
    if externalCanAct[characterId] == false then
        return false
    end

    local postureState = PostureSystem.getPostureState(characterId)
    return postureState ~= 'guardBroken' and postureState ~= 'staggered'
end

local function isLegalTransition(fromState: LocomotionState, toState: LocomotionState): boolean
    local transitions = LEGAL_TRANSITIONS[fromState]
    return transitions ~= nil and transitions[toState] == true
end

local function applyStateTransition(
    state: CharacterLocomotionState,
    toState: LocomotionState,
    reason: string?
): TransitionResult
    local fromState = state.state
    state.state = toState
    state.stateStartTime = os.clock()
    state.lastTransitionAt = state.stateStartTime
    state.lastTransitionReason = reason
    state.lastRejectedReason = nil
    state.lastRejectedAt = nil
    state.isCombatTagged = CombatTagService.isTagged(state.characterId)

    if toState == 'sprint' then
        state.isSprinting = true
        state.sprintStartTime = state.stateStartTime
        for _, callback in pairs(sprintStartCallbacks) do
            callback(state.characterId)
        end
    elseif fromState == 'sprint' and toState ~= 'sprint' then
        state.isSprinting = false
        state.sprintStartTime = nil
        for _, callback in pairs(sprintEndCallbacks) do
            callback(state.characterId)
        end
    end

    if toState == 'landRecovery' then
        state.landRecoveryDuration = MovementConfig.landRecoveryDuration
        for _, callback in pairs(landRecoveryCallbacks) do
            callback(state.characterId, MovementConfig.landRecoveryDuration)
        end
    elseif fromState == 'landRecovery' then
        state.landRecoveryDuration = nil
    end

    if toState == 'slide' then
        state.slideDuration = MovementConfig.slide.duration
    elseif fromState == 'slide' then
        state.slideDuration = nil
        state.slideDirection = nil
    end

    if toState == 'airDash' then
        state.airDashCharges = math.max(0, (state.airDashCharges or 0) - 1)
    elseif toState == 'airborne' and fromState ~= 'airDash' then
        state.airDashCharges = MovementConfig.airDash.availablePerAirborne
    elseif toState == 'landRecovery' or toState == 'idle' or toState == 'walk' then
        state.airDashCharges = MovementConfig.airDash.availablePerAirborne
        state.airDashDirection = nil
    end

    state.isCrouching = toState == 'crouch' or toState == 'strafe'
    state.isHidden = state.isCrouching
    state.isStrafeLocked = state.isCrouching

    if toState ~= 'strafe' and toState ~= 'crouch' then
        state.isStrafeLocked = false
        state.strafeDirection = nil
    end

    if toState == 'stunned' then
        state.isSprinting = false
        state.sprintStartTime = nil
        for _, callback in pairs(stunnedCallbacks) do
            callback(state.characterId)
        end
    end

    emitStateChange(state.characterId, fromState, toState, reason)
    return {
        valid = true,
        reason = nil,
        fromState = fromState,
        toState = toState,
    }
end

local function reject(
    state: CharacterLocomotionState,
    toState: LocomotionState,
    reason: MovementTypes.MovementRejectionReason
): TransitionResult
    state.lastRejectedReason = reason
    state.lastRejectedAt = os.clock()
    pushRejectedLog(state.characterId, state.state, toState, reason)
    return {
        valid = false,
        reason = reason,
        fromState = state.state,
        toState = toState,
    }
end

local function requestTransition(
    characterId: string,
    playerId: string,
    toState: LocomotionState,
    reason: string?,
    guard: ((
        state: CharacterLocomotionState
    ) -> MovementTypes.MovementRejectionReason?)?
): TransitionResult
    local state = getOrCreateStateRecord(characterId, playerId)

    if state.state == toState then
        return {
            valid = true,
            reason = nil,
            fromState = state.state,
            toState = toState,
        }
    end

    if not isLegalTransition(state.state, toState) then
        return reject(state, toState, 'illegal_transition')
    end

    if toState ~= 'stunned' and not canAct(characterId) then
        return reject(state, toState, 'illegal_source_state')
    end

    if guard then
        local guardReason = guard(state)
        if guardReason then
            return reject(state, toState, guardReason)
        end
    end

    return applyStateTransition(state, toState, reason)
end

function LocomotionStateMachine.getOrCreateState(
    characterId: string,
    playerId: string
): CharacterLocomotionState
    return getOrCreateStateRecord(characterId, playerId)
end

function LocomotionStateMachine.getState(characterId: string): CharacterLocomotionState?
    return characterStates[characterId]
end

function LocomotionStateMachine.getCurrentState(characterId: string): LocomotionState
    local state = characterStates[characterId]
    if not state then
        return 'idle'
    end
    return state.state
end

function LocomotionStateMachine.setCanAct(characterId: string, can: boolean)
    externalCanAct[characterId] = can
end

function LocomotionStateMachine.canAct(characterId: string): boolean
    return canAct(characterId)
end

function LocomotionStateMachine.tryWalk(characterId: string, playerId: string?): TransitionResult
    local state = getOrCreateStateRecord(characterId, playerId or characterId)

    if state.state == 'walk' then
        return requestTransition(characterId, state.playerId, 'idle', 'walk_stop', nil)
    end

    return requestTransition(characterId, state.playerId, 'walk', 'walk_start', function(current)
        if current.state == 'landRecovery' then
            return 'illegal_source_state'
        end
        return nil
    end)
end

function LocomotionStateMachine.trySprint(characterId: string, playerId: string?): TransitionResult
    local state = getOrCreateStateRecord(characterId, playerId or characterId)

    if state.state == 'sprint' then
        return LocomotionStateMachine.stopSprint(characterId)
    end

    if state.state ~= 'walk' and state.state ~= 'strafe' and state.state ~= 'crouch' then
        return reject(state, 'sprint', 'sprint_guard_failed')
    end

    return requestTransition(characterId, state.playerId, 'sprint', 'sprint_start', function()
        if
            StaminaSystem.getStaminaPercent(characterId)
            < MovementConfig.sprintMinStaminaPercent
        then
            return 'insufficient_stamina'
        end
        return nil
    end)
end

function LocomotionStateMachine.stopSprint(characterId: string): TransitionResult
    local state = characterStates[characterId]
    if not state then
        return {
            valid = false,
            reason = 'no_state',
            fromState = 'idle',
            toState = 'walk',
        }
    end

    if state.state ~= 'sprint' then
        return reject(state, 'walk', 'illegal_source_state')
    end

    return requestTransition(characterId, state.playerId, 'walk', 'sprint_stop', nil)
end

function LocomotionStateMachine.tryStrafe(
    characterId: string,
    playerId: string?,
    direction: Vector3?
): TransitionResult
    return LocomotionStateMachine.tryCrouch(characterId, playerId, direction)
end

function LocomotionStateMachine.tryCrouch(
    characterId: string,
    playerId: string?,
    direction: Vector3?
): TransitionResult
    local state = getOrCreateStateRecord(characterId, playerId or characterId)

    if state.state == 'strafe' or state.state == 'crouch' then
        return LocomotionStateMachine.exitCrouch(characterId)
    end

    local result = requestTransition(
        characterId,
        state.playerId,
        'crouch',
        'crouch_start',
        function(current)
            if
                current.state ~= 'idle'
                and current.state ~= 'walk'
                and current.state ~= 'sprint'
            then
                return 'illegal_source_state'
            end
            return nil
        end
    )

    if result.valid then
        state.isStrafeLocked = true
        state.strafeDirection = direction
    end

    return result
end

function LocomotionStateMachine.exitStrafe(characterId: string): TransitionResult
    return LocomotionStateMachine.exitCrouch(characterId)
end

function LocomotionStateMachine.exitCrouch(characterId: string): TransitionResult
    local state = characterStates[characterId]
    if not state then
        return {
            valid = false,
            reason = 'no_state',
            fromState = 'idle',
            toState = 'idle',
        }
    end

    if state.state ~= 'strafe' and state.state ~= 'crouch' then
        return reject(state, 'idle', 'illegal_source_state')
    end

    local nextState = if state.strafeDirection ~= nil then 'walk' else 'idle'
    return requestTransition(characterId, state.playerId, nextState, 'crouch_stop', nil)
end

function LocomotionStateMachine.tryJumpSquat(
    characterId: string,
    playerId: string?
): TransitionResult
    local state = getOrCreateStateRecord(characterId, playerId or characterId)
    return requestTransition(
        characterId,
        state.playerId,
        'jumpSquat',
        'jump_start',
        function(current)
            if
                current.state ~= 'idle'
                and current.state ~= 'walk'
                and current.state ~= 'sprint'
                and current.state ~= 'strafe'
                and current.state ~= 'crouch'
            then
                return 'illegal_source_state'
            end
            return nil
        end
    )
end

function LocomotionStateMachine.markAirborne(characterId: string): TransitionResult
    local state = characterStates[characterId]
    if not state then
        return {
            valid = false,
            reason = 'no_state',
            fromState = 'idle',
            toState = 'airborne',
        }
    end

    return requestTransition(characterId, state.playerId, 'airborne', 'jump_launch', nil)
end

function LocomotionStateMachine.markLanded(characterId: string): TransitionResult
    local state = characterStates[characterId]
    if not state then
        return {
            valid = false,
            reason = 'no_state',
            fromState = 'idle',
            toState = 'landRecovery',
        }
    end

    return requestTransition(characterId, state.playerId, 'landRecovery', 'landed', nil)
end

function LocomotionStateMachine.trySlide(characterId: string, playerId: string?): TransitionResult
    return LocomotionStateMachine.trySlideWithDirection(characterId, playerId, nil)
end

function LocomotionStateMachine.trySlideWithDirection(
    characterId: string,
    playerId: string?,
    direction: Vector3?
): TransitionResult
    local state = getOrCreateStateRecord(characterId, playerId or characterId)
    local result = requestTransition(
        characterId,
        state.playerId,
        'slide',
        'slide_start',
        function(current)
            if current.state ~= 'walk' and current.state ~= 'sprint' then
                return 'illegal_source_state'
            end
            if not StaminaSystem.consumeStamina(characterId, MovementConfig.slide.staminaCost) then
                return 'insufficient_stamina'
            end
            return nil
        end
    )

    if result.valid then
        local normalizedDirection = normalizeDirection(direction)
        if normalizedDirection then
            state.slideDirection = normalizedDirection
        elseif normalizeDirection(state.strafeDirection) then
            state.slideDirection = normalizeDirection(state.strafeDirection)
        end
    end

    return result
end

function LocomotionStateMachine.trySlideJump(
    characterId: string,
    playerId: string?,
    direction: Vector3?
): TransitionResult
    local state = getOrCreateStateRecord(characterId, playerId or characterId)
    if state.state ~= 'slide' then
        return reject(state, 'airborne', 'illegal_source_state')
    end

    local normalizedDirection = normalizeDirection(direction)
    if normalizedDirection then
        state.slideDirection = normalizedDirection
    end

    return requestTransition(characterId, state.playerId, 'airborne', 'slide_jump', nil)
end

function LocomotionStateMachine.tryAirDash(
    characterId: string,
    playerId: string?,
    direction: Vector3?
): TransitionResult
    local state = getOrCreateStateRecord(characterId, playerId or characterId)
    if state.state ~= 'airborne' then
        return reject(state, 'airDash', 'illegal_source_state')
    end
    if (state.airDashCharges or 0) <= 0 then
        return reject(state, 'airDash', 'cooldown')
    end

    local normalizedDirection = normalizeDirection(direction)
    if normalizedDirection then
        state.airDashDirection = normalizedDirection
    end

    return requestTransition(characterId, state.playerId, 'airDash', 'air_dash', nil)
end

function LocomotionStateMachine.forceTransition(
    characterId: string,
    toState: LocomotionState,
    reason: string?
)
    local state = characterStates[characterId]
    if not state then
        return
    end

    if state.state == toState then
        return
    end

    applyStateTransition(state, toState, reason)
end

function LocomotionStateMachine.onDodgeStateChanged(
    characterId: string,
    dodgeState: MovementTypes.DodgeState
)
    local state = characterStates[characterId]
    if not state then
        return
    end

    if dodgeState == 'travel' or dodgeState == 'iframe' or dodgeState == 'startup' then
        state.isSprinting = false
        state.sprintStartTime = nil
    elseif dodgeState == 'idle' and state.state == 'stunned' and canAct(characterId) then
        applyStateTransition(state, 'idle', 'dodge_finished')
    end
end

function LocomotionStateMachine.update(now: number?, _deltaTime: number?)
    local timestamp = now or os.clock()

    for characterId, state in pairs(characterStates) do
        state.isCombatTagged = CombatTagService.isTagged(characterId, timestamp)

        local postureState = PostureSystem.getPostureState(characterId)
        if
            (
                postureState == 'guardBroken'
                or postureState == 'staggered'
                or externalCanAct[characterId] == false
            ) and state.state ~= 'stunned'
        then
            applyStateTransition(state, 'stunned', 'posture_lock')
        elseif
            postureState == 'normal'
            and externalCanAct[characterId] ~= false
            and state.state == 'stunned'
        then
            applyStateTransition(state, 'idle', 'stun_recovered')
        end

        if state.state == 'jumpSquat' then
            if timestamp - state.stateStartTime >= MovementConfig.jumpSquatDuration then
                applyStateTransition(state, 'airborne', 'jump_launch')
            end
        elseif state.state == 'airDash' then
            if timestamp - state.stateStartTime >= MovementConfig.airDash.duration then
                applyStateTransition(state, 'airborne', 'air_dash_complete')
            end
        elseif state.state == 'landRecovery' and state.landRecoveryDuration then
            if timestamp - state.stateStartTime >= state.landRecoveryDuration then
                applyStateTransition(state, 'idle', 'land_recovery_done')
            end
        elseif state.state == 'slide' and state.slideDuration then
            if timestamp - state.stateStartTime >= state.slideDuration then
                applyStateTransition(state, 'idle', 'slide_complete')
            end
        elseif state.state == 'sprint' then
            if
                StaminaSystem.getStaminaPercent(characterId)
                < MovementConfig.sprintMinStaminaPercent
            then
                applyStateTransition(state, 'walk', 'sprint_stamina_depleted')
            end
        end
    end
end

function LocomotionStateMachine.getAllStates(): { [string]: CharacterLocomotionState }
    return characterStates
end

function LocomotionStateMachine.getEffectiveSpeed(characterId: string): number
    local state = characterStates[characterId]
    if not state then
        return MovementConfig.walkSpeed
    end

    if state.state == 'sprint' then
        return MovementConfig.sprintSpeed
    end
    if state.state == 'crouch' then
        return MovementConfig.crouchSpeed
    end
    if state.state == 'airDash' then
        return MovementConfig.airDash.speed
    end
    if state.state == 'strafe' or state.state == 'landRecovery' then
        return MovementConfig.strafeSpeed
    end
    if state.state == 'slide' then
        return MovementConfig.slide.speed
    end
    if state.state == 'stunned' or state.state == 'jumpSquat' then
        return 0
    end
    return MovementConfig.walkSpeed
end

function LocomotionStateMachine.getRecentRejectedTransitions(): { RejectionLog }
    return rejectionLogs
end

function LocomotionStateMachine.getDebugInfo(characterId: string): { [string]: any }?
    local state = characterStates[characterId]
    if not state then
        return nil
    end

    return {
        state = state.state,
        isSprinting = state.isSprinting,
        isCrouching = state.isCrouching,
        isHidden = state.isHidden,
        isStrafeLocked = state.isStrafeLocked,
        slideDirection = state.slideDirection,
        airDashDirection = state.airDashDirection,
        airDashCharges = state.airDashCharges,
        strafeDirection = state.strafeDirection,
        lastTransitionReason = state.lastTransitionReason,
        lastRejectedReason = state.lastRejectedReason,
        effectiveSpeed = LocomotionStateMachine.getEffectiveSpeed(characterId),
        isCombatTagged = state.isCombatTagged,
    }
end

function LocomotionStateMachine.clearState(characterId: string)
    characterStates[characterId] = nil
    externalCanAct[characterId] = nil
end

function LocomotionStateMachine.clearAll()
    table.clear(characterStates)
    table.clear(externalCanAct)
    table.clear(rejectionLogs)
end

function LocomotionStateMachine.onStateChange(callback: (
    characterId: string,
    from: LocomotionState,
    to: LocomotionState,
    reason: string?
) -> ())
    stateChangeCallbacks[tostring(callback)] = callback
end

function LocomotionStateMachine.onRejectedTransition(callback: (
    characterId: string,
    reason: string
) -> ())
    rejectionCallbacks[tostring(callback)] = callback
end

function LocomotionStateMachine.onSprintStart(callback: (characterId: string) -> ())
    sprintStartCallbacks[tostring(callback)] = callback
end

function LocomotionStateMachine.onSprintEnd(callback: (characterId: string) -> ())
    sprintEndCallbacks[tostring(callback)] = callback
end

function LocomotionStateMachine.onStunned(callback: (characterId: string) -> ())
    stunnedCallbacks[tostring(callback)] = callback
end

function LocomotionStateMachine.onLandRecovery(
    callback: (characterId: string, duration: number) -> ()
)
    landRecoveryCallbacks[tostring(callback)] = callback
end

if Players then
    Players.PlayerRemoving:Connect(function(player)
        local character = player.Character
        if character then
            LocomotionStateMachine.clearState(character.Name)
        end
    end)
end

return LocomotionStateMachine
