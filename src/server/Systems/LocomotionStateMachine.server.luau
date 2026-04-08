--[[
    LocomotionStateMachine - Server authoritative locomotion state machine.
    Manages movement states: idle / walk / sprint / strafe / dodgeXxx / landRecovery / stunned.
    Server is the single source of truth for state validity.
    MovementService drives the tick loop.
]]

local Players = game:GetService('Players')

local MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)
local MovementTypes = require(script.Parent.Parent.Parent.Shared.Types.MovementTypes)
local StaminaSystem = require(script.Parent.Parent.StaminaSystem)

export type CharacterLocomotionState = MovementTypes.CharacterLocomotionState

local LocomotionStateMachine = {}

-- Per-character locomotion states
local characterStates: { [string]: CharacterLocomotionState } = {}

-- Character -> combat state machine reference (set by CombatService integration)
local characterCanAct: { [string]: boolean } = {}

-- Callbacks for state transitions
local stateChangeCallbacks: {
    [string]: (
        characterId: string,
        from: MovementTypes.LocomotionState,
        to: MovementTypes.LocomotionState
    ) -> (),
} =
    {}
local sprintStartCallbacks: { [string]: (characterId: string) -> () } = {}
local sprintEndCallbacks: { [string]: (characterId: string) -> () } = {}
local stunnedCallbacks: { [string]: (characterId: string) -> () } = {}
local landRecoveryCallbacks: { [string]: (characterId: string, duration: number) -> () } = {}

-- Transition guard: can this character act?
local function canAct(characterId: string): boolean
    return characterCanAct[characterId] ~= false
end

-- Get or create locomotion state
function LocomotionStateMachine.getOrCreateState(
    characterId: string,
    playerId: string
): CharacterLocomotionState
    if characterStates[characterId] then
        return characterStates[characterId]
    end

    local state: CharacterLocomotionState = {
        characterId = characterId,
        playerId = playerId,
        state = 'idle',
        stateStartTime = os.clock(),
        isSprinting = false,
        sprintStartTime = nil,
        landRecoveryDuration = nil,
        isStrafeLocked = false,
        strafeDirection = nil,
    }

    characterStates[characterId] = state
    characterCanAct[characterId] = true
    return state
end

-- Get current state
function LocomotionStateMachine.getState(characterId: string): CharacterLocomotionState?
    return characterStates[characterId]
end

-- Set can-act flag (called by CombatService when posture breaks or stagger triggers)
function LocomotionStateMachine.setCanAct(characterId: string, can: boolean)
    characterCanAct[characterId] = can
    local state = characterStates[characterId]
    if not state then
        return
    end

    if not can and state.state ~= 'stunned' then
        LocomotionStateMachine.forceTransition(characterId, 'stunned', 'posture_break')
    elseif can and state.state == 'stunned' then
        LocomotionStateMachine.forceTransition(characterId, 'idle', 'stun_recovered')
    end
end

-- Get whether character can act
function LocomotionStateMachine.canAct(characterId: string): boolean
    return characterCanAct[characterId] ~= false
end

-- Transition helper
local function tryTransition(
    characterId: string,
    toState: MovementTypes.LocomotionState,
    guard: (state: CharacterLocomotionState) -> boolean,
    reason: string
): MovementTypes.TransitionResult
    local state = characterStates[characterId]
    if not state then
        return { valid = false, reason = 'no_state', fromState = 'idle', toState = toState }
    end

    if state.state == toState then
        return { valid = true, reason = nil, fromState = state.state, toState = toState }
    end

    if not guard(state) then
        return { valid = false, reason = reason, fromState = state.state, toState = toState }
    end

    local fromState = state.state
    state.state = toState
    state.stateStartTime = os.clock()

    if toState == 'sprint' then
        state.isSprinting = true
        state.sprintStartTime = os.clock()
        LocomotionStateMachine.fireSprintStart(characterId)
    elseif fromState == 'sprint' then
        state.isSprinting = false
        state.sprintStartTime = nil
        LocomotionStateMachine.fireSprintEnd(characterId)
    end

    if toState == 'landRecovery' then
        state.landRecoveryDuration = MovementConfig.landRecoveryDuration
        LocomotionStateMachine.fireLandRecovery(characterId, state.landRecoveryDuration)
    elseif fromState == 'landRecovery' then
        state.landRecoveryDuration = nil
    end

    if toState == 'stunned' then
        state.isSprinting = false
        state.sprintStartTime = nil
        LocomotionStateMachine.fireStunned(characterId)
    end

    LocomotionStateMachine.fireStateChange(characterId, fromState, toState)
    return { valid = true, reason = nil, fromState = fromState, toState = toState }
end

-- Force transition without guard (for server-authoritative events)
function LocomotionStateMachine.forceTransition(
    characterId: string,
    toState: MovementTypes.LocomotionState,
    reason: string
)
    local state = characterStates[characterId]
    if not state or state.state == toState then
        return
    end

    local fromState = state.state
    state.state = toState
    state.stateStartTime = os.clock()

    if fromState == 'sprint' then
        state.isSprinting = false
        state.sprintStartTime = nil
        LocomotionStateMachine.fireSprintEnd(characterId)
    end

    if toState == 'landRecovery' then
        state.landRecoveryDuration = MovementConfig.landRecoveryDuration
        LocomotionStateMachine.fireLandRecovery(characterId, state.landRecoveryDuration)
    elseif fromState == 'landRecovery' then
        state.landRecoveryDuration = nil
    end

    if toState == 'stunned' then
        state.isSprinting = false
        state.sprintStartTime = nil
        LocomotionStateMachine.fireStunned(characterId)
    end

    LocomotionStateMachine.fireStateChange(characterId, fromState, toState)
end

-- Attempt: idle <-> walk
function LocomotionStateMachine.tryWalk(characterId: string): MovementTypes.TransitionResult
    local state = characterStates[characterId]
    if not state then
        return { valid = false, reason = 'no_state', fromState = 'idle', toState = 'walk' }
    end

    if state.state == 'walk' then
        return { valid = true, reason = nil, fromState = 'walk', toState = 'idle' }
    end

    return tryTransition(characterId, 'walk', function(s)
        if not canAct(characterId) then
            return false
        end
        local dodgeStates =
            { dodgeStartup = true, dodgeIFrame = true, dodgeTravel = true, dodgeRecovery = true }
        if dodgeStates[s.state] then
            return false
        end
        if s.state == 'landRecovery' or s.state == 'stunned' then
            return false
        end
        return true
    end, 'cannot_walk')
end

-- Attempt: walk/sprint transition
function LocomotionStateMachine.trySprint(characterId: string): MovementTypes.TransitionResult
    local state = characterStates[characterId]
    if not state then
        return { valid = false, reason = 'no_state', fromState = 'idle', toState = 'sprint' }
    end

    if state.state == 'sprint' then
        -- Stop sprinting
        return LocomotionStateMachine.stopSprint(characterId)
    end

    return tryTransition(characterId, 'sprint', function(s)
        if not canAct(characterId) then
            return false
        end
        if s.state == 'idle' then
            return false
        end
        local dodgeStates =
            { dodgeStartup = true, dodgeIFrame = true, dodgeTravel = true, dodgeRecovery = true }
        if dodgeStates[s.state] then
            return false
        end
        if s.state == 'landRecovery' or s.state == 'stunned' then
            return false
        end
        local staminaPercent = StaminaSystem.getStaminaPercent(characterId)
        if staminaPercent < MovementConfig.sprintMinStaminaPercent then
            return false
        end
        return true
    end, 'sprint_guard_failed')
end

-- Stop sprint
function LocomotionStateMachine.stopSprint(characterId: string): MovementTypes.TransitionResult
    local state = characterStates[characterId]
    if not state then
        return { valid = false, reason = 'no_state', fromState = 'idle', toState = 'idle' }
    end

    if state.state ~= 'sprint' then
        return {
            valid = false,
            reason = 'not_sprinting',
            fromState = state.state,
            toState = state.state,
        }
    end

    return tryTransition(characterId, 'walk', function(_)
        return true
    end, 'stop_sprint')
end

-- Attempt strafe
function LocomotionStateMachine.tryStrafe(
    characterId: string,
    direction: Vector3?
): MovementTypes.TransitionResult
    local state = characterStates[characterId]
    if not state then
        return { valid = false, reason = 'no_state', fromState = 'idle', toState = 'strafe' }
    end

    if state.state == 'strafe' then
        return LocomotionStateMachine.exitStrafe(characterId)
    end

    return tryTransition(characterId, 'strafe', function(s)
        if not canAct(characterId) then
            return false
        end
        local dodgeStates =
            { dodgeStartup = true, dodgeIFrame = true, dodgeTravel = true, dodgeRecovery = true }
        if dodgeStates[s.state] then
            return false
        end
        if s.state == 'landRecovery' or s.state == 'stunned' then
            return false
        end
        return true
    end, 'cannot_strafe')
end

-- Exit strafe
function LocomotionStateMachine.exitStrafe(characterId: string): MovementTypes.TransitionResult
    local state = characterStates[characterId]
    if not state then
        return { valid = false, reason = 'no_state', fromState = 'idle', toState = 'idle' }
    end

    if state.state ~= 'strafe' then
        return {
            valid = false,
            reason = 'not_strafing',
            fromState = state.state,
            toState = state.state,
        }
    end

    state.isStrafeLocked = false
    state.strafeDirection = nil
    return tryTransition(characterId, 'idle', function(_)
        return true
    end, 'exit_strafe')
end

-- Enter dodge sequence (called by DodgeStateMachine when dodge starts)
function LocomotionStateMachine.onDodgeStarted(
    characterId: string,
    phase: 'startup' | 'iframe' | 'travel' | 'recovery'
)
    local phaseToState: { [string]: MovementTypes.LocomotionState } = {
        startup = 'dodgeStartup',
        iframe = 'dodgeIFrame',
        travel = 'dodgeTravel',
        recovery = 'dodgeRecovery',
    }

    local toState = phaseToState[phase]
    if not toState then
        return
    end

    local state = characterStates[characterId]
    if not state then
        return
    end

    local fromState = state.state
    state.state = toState
    state.stateStartTime = os.clock()

    if fromState == 'sprint' then
        state.isSprinting = false
        state.sprintStartTime = nil
        LocomotionStateMachine.fireSprintEnd(characterId)
    end

    LocomotionStateMachine.fireStateChange(characterId, fromState, toState)
end

-- Dodge finished (called by DodgeStateMachine when cooldown ends)
function LocomotionStateMachine.onDodgeFinished(characterId: string)
    LocomotionStateMachine.forceTransition(characterId, 'idle', 'dodge_finished')
end

-- Update tick (called every server heartbeat)
function LocomotionStateMachine.update()
    local now = os.clock()

    for characterId: string, state: CharacterLocomotionState in pairs(characterStates) do
        -- Sprint stamina gate: if sprinting but stamina below threshold, force to walk
        if state.state == 'sprint' then
            local staminaPercent = StaminaSystem.getStaminaPercent(characterId)
            if staminaPercent < MovementConfig.sprintMinStaminaPercent then
                LocomotionStateMachine.forceTransition(
                    characterId,
                    'walk',
                    'sprint_stamina_depleted'
                )
            end
        end

        -- Land recovery auto-transition
        if state.state == 'landRecovery' and state.landRecoveryDuration then
            local elapsed = now - state.stateStartTime
            if elapsed >= state.landRecoveryDuration then
                LocomotionStateMachine.forceTransition(characterId, 'idle', 'land_recovery_done')
            end
        end
    end
end

-- Get movement speed for current state
function LocomotionStateMachine.getWalkSpeed(characterId: string): number
    return MovementConfig.walkSpeed
end

function LocomotionStateMachine.getSprintSpeed(characterId: string): number
    return MovementConfig.sprintSpeed
end

function LocomotionStateMachine.getStrafeSpeed(characterId: string): number
    return MovementConfig.strafeSpeed
end

-- Get all character states (for iteration by MovementService)
function LocomotionStateMachine.getAllStates(): { [string]: CharacterLocomotionState }
    return characterStates
end

-- Get effective speed (considering state)
function LocomotionStateMachine.getEffectiveSpeed(characterId: string): number
    local state = characterStates[characterId]
    if not state then
        return MovementConfig.walkSpeed
    end

    if state.state == 'sprint' then
        return MovementConfig.sprintSpeed
    elseif state.state == 'strafe' then
        return MovementConfig.strafeSpeed
    elseif
        state.state == 'dodgeStartup'
        or state.state == 'dodgeIFrame'
        or state.state == 'dodgeTravel'
    then
        return 0
    elseif state.state == 'dodgeRecovery' then
        return MovementConfig.strafeSpeed
    elseif state.state == 'landRecovery' then
        return MovementConfig.strafeSpeed
    elseif state.state == 'stunned' then
        return 0
    else
        return MovementConfig.walkSpeed
    end
end

-- Debug info
function LocomotionStateMachine.getDebugInfo(characterId: string): { [string]: any }?
    local state = characterStates[characterId]
    if not state then
        return nil
    end

    return {
        state = state.state,
        isSprinting = state.isSprinting,
        isStrafeLocked = state.isStrafeLocked,
        canAct = characterCanAct[characterId] or false,
        staminaPercent = StaminaSystem.getStaminaPercent(characterId),
        effectiveSpeed = LocomotionStateMachine.getEffectiveSpeed(characterId),
    }
end

-- Clear state
function LocomotionStateMachine.clearState(characterId: string)
    local state = characterStates[characterId]
    if state and state.isSprinting then
        LocomotionStateMachine.fireSprintEnd(characterId)
    end
    characterStates[characterId] = nil
    characterCanAct[characterId] = nil
end

-- Callbacks: state change
function LocomotionStateMachine.onStateChange(callback: (
    characterId: string,
    from: MovementTypes.LocomotionState,
    to: MovementTypes.LocomotionState
) -> ())
    local hookId = tostring(callback)
    stateChangeCallbacks[hookId] = callback
end

function LocomotionStateMachine.onSprintStart(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    sprintStartCallbacks[hookId] = callback
end

function LocomotionStateMachine.onSprintEnd(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    sprintEndCallbacks[hookId] = callback
end

function LocomotionStateMachine.onStunned(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    stunnedCallbacks[hookId] = callback
end

function LocomotionStateMachine.onLandRecovery(
    callback: (characterId: string, duration: number) -> ()
)
    local hookId = tostring(callback)
    landRecoveryCallbacks[hookId] = callback
end

function LocomotionStateMachine.fireStateChange(
    characterId: string,
    from: MovementTypes.LocomotionState,
    to: MovementTypes.LocomotionState
)
    for _, callback in pairs(stateChangeCallbacks) do
        callback(characterId, from, to)
    end
end

function LocomotionStateMachine.fireSprintStart(characterId: string)
    for _, callback in pairs(sprintStartCallbacks) do
        callback(characterId)
    end
end

function LocomotionStateMachine.fireSprintEnd(characterId: string)
    for _, callback in pairs(sprintEndCallbacks) do
        callback(characterId)
    end
end

function LocomotionStateMachine.fireStunned(characterId: string)
    for _, callback in pairs(stunnedCallbacks) do
        callback(characterId)
    end
end

function LocomotionStateMachine.fireLandRecovery(characterId: string, duration: number)
    for _, callback in pairs(landRecoveryCallbacks) do
        callback(characterId, duration)
    end
end

-- Clean up on player leave
Players.PlayerRemoving:Connect(function(player)
    local character = player.Character
    if character then
        LocomotionStateMachine.clearState(character.Name)
    end
end)

return LocomotionStateMachine
