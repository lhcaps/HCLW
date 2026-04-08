--[[
    Locomotion.spec.luau - Test suite for LocomotionStateMachine.
    Tests valid transitions, invalid transitions, and stamina gate behavior.
]]

local RunService = game:GetService('RunService')

-- Mock modules for testing without full game environment
local MovementConfig = {
    walkSpeed = 16,
    sprintSpeed = 22,
    strafeSpeed = 12,
    sprintStaminaCostPerSecond = 8,
    sprintMinStaminaPercent = 0.20,
    landRecoveryDuration = 0.15,
    dodge = {
        startup = 0.05,
        iFrameWindow = 0.12,
        travel = 0.21,
        recovery = 0.19,
        cooldown = 0.50,
        staminaCost = 18,
        staminaCostHeavy = 24,
    },
}

local MovementTypes = {
    LocomotionState = {
        IDLE = 'idle',
        WALK = 'walk',
        SPRINT = 'sprint',
        STRAFE = 'strafe',
        DODGE_STARTUP = 'dodgeStartup',
        DODGE_IFRAME = 'dodgeIFrame',
        DODGE_TRAVEL = 'dodgeTravel',
        DODGE_RECOVERY = 'dodgeRecovery',
        LAND_RECOVERY = 'landRecovery',
        STUNNED = 'stunned',
    },
}

-- Minimal StaminaSystem mock
local StaminaSystem = {}
local staminaStates = {}

function StaminaSystem.getOrCreateState(characterId: string, playerId: string)
    if not staminaStates[characterId] then
        staminaStates[characterId] = {
            stamina = 100,
            maxStamina = 100,
            lastUseTime = 0,
            isRegenerating = true,
        }
    end
    return staminaStates[characterId]
end

function StaminaSystem.getStaminaPercent(characterId: string): number
    local state = staminaStates[characterId]
    if not state then
        return 1
    end
    return state.stamina / state.maxStamina
end

function StaminaSystem.consumeStamina(characterId: string, amount: number): boolean
    local state = staminaStates[characterId]
    if not state or state.stamina < amount then
        return false
    end
    state.stamina -= amount
    return true
end

-- Test utilities
local function assertEqual(actual: any, expected: any, msg: string)
    if actual ~= expected then
        error(
            string.format(
                '[ASSERTION FAILED] %s\n  expected: %s\n  actual: %s',
                msg,
                tostring(expected),
                tostring(actual)
            )
        )
    end
end

local function assertTrue(value: any, msg: string)
    if value ~= true then
        error(string.format('[ASSERTION FAILED] %s (expected true, got %s)', msg, tostring(value)))
    end
end

local function assertFalse(value: any, msg: string)
    if value ~= false then
        error(string.format('[ASSERTION FAILED] %s (expected false, got %s)', msg, tostring(value)))
    end
end

local function it(name: string, fn: () -> ())
    local success, err = pcall(fn)
    if success then
        print(string.format('[PASS] %s', name))
    else
        print(string.format('[FAIL] %s\n  %s', name, err))
    end
end

-- Minimal LocomotionStateMachine under test (isolated copy for spec)
local LocomotionStateMachine = {}
local characterStates = {}
local characterCanAct = {}
local callbacks = {}

function LocomotionStateMachine.getOrCreateState(characterId: string, playerId: string)
    if characterStates[characterId] then
        return characterStates[characterId]
    end
    characterStates[characterId] = {
        characterId = characterId,
        playerId = playerId,
        state = 'idle',
        stateStartTime = os.clock(),
        isSprinting = false,
        isStrafeLocked = false,
        landRecoveryDuration = nil,
    }
    characterCanAct[characterId] = true
    return characterStates[characterId]
end

function LocomotionStateMachine.getState(characterId: string)
    return characterStates[characterId]
end

function LocomotionStateMachine.setCanAct(characterId: string, can: boolean)
    characterCanAct[characterId] = can
end

function LocomotionStateMachine.canAct(characterId: string): boolean
    return characterCanAct[characterId] ~= false
end

function LocomotionStateMachine.trySprint(characterId: string)
    local state = characterStates[characterId]
    if not state then
        return { valid = false, reason = 'no_state' }
    end
    if state.state == 'sprint' then
        return { valid = true }
    end
    if not LocomotionStateMachine.canAct(characterId) then
        return { valid = false, reason = 'cannot_act' }
    end
    if state.state == 'idle' then
        return { valid = false, reason = 'cannot_sprint_from_idle' }
    end
    if state.state == 'landRecovery' or state.state == 'stunned' then
        return { valid = false, reason = 'state_blocked' }
    end
    local staminaPercent = StaminaSystem.getStaminaPercent(characterId)
    if staminaPercent < MovementConfig.sprintMinStaminaPercent then
        return { valid = false, reason = 'sprint_guard_failed' }
    end
    state.state = 'sprint'
    state.isSprinting = true
    return { valid = true }
end

function LocomotionStateMachine.stopSprint(characterId: string)
    local state = characterStates[characterId]
    if not state then
        return { valid = false }
    end
    if state.state ~= 'sprint' then
        return { valid = false }
    end
    state.state = 'idle'
    state.isSprinting = false
    return { valid = true }
end

function LocomotionStateMachine.forceTransition(characterId: string, toState: string)
    local state = characterStates[characterId]
    if not state or state.state == toState then
        return
    end
    if state.state == 'sprint' then
        state.isSprinting = false
    end
    state.state = toState
end

function LocomotionStateMachine.onDodgeStarted(characterId: string, phase: string)
    local phaseMap = {
        startup = 'dodgeStartup',
        iframe = 'dodgeIFrame',
        travel = 'dodgeTravel',
        recovery = 'dodgeRecovery',
    }
    local toState = phaseMap[phase]
    if not toState then
        return
    end
    local state = characterStates[characterId]
    if not state then
        return
    end
    if state.state == 'sprint' then
        state.isSprinting = false
    end
    state.state = toState
end

function LocomotionStateMachine.clearState(characterId: string)
    characterStates[characterId] = nil
end

-- =============================================================================
-- TESTS
-- =============================================================================

print('\n=== LocomotionStateMachine Tests ===\n')

it('can create state for new character', function()
    local state = LocomotionStateMachine.getOrCreateState('char1', 'player1')
    assertEqual(state.state, 'idle', 'initial state should be idle')
    assertTrue(state.isSprinting == false, 'should not be sprinting initially')
end)

it('can transition walk -> sprint when stamina is sufficient', function()
    local charId = 'char_sprint_ok'
    StaminaSystem.getOrCreateState(charId, 'player1').stamina = 100
    LocomotionStateMachine.getOrCreateState(charId, 'player1').state = 'walk'
    local result = LocomotionStateMachine.trySprint(charId)
    assertTrue(result.valid, 'should allow sprint from walk')
    local s = LocomotionStateMachine.getState(charId)
    assertEqual(s.state, 'sprint', 'state should be sprint')
    assertTrue(s.isSprinting, 'isSprinting flag should be true')
end)

it('REJECTED: sprint from idle without movement', function()
    local charId = 'char_sprint_idle'
    StaminaSystem.getOrCreateState(charId, 'player1').stamina = 100
    LocomotionStateMachine.getOrCreateState(charId, 'player1').state = 'idle'
    local result = LocomotionStateMachine.trySprint(charId)
    assertFalse(result.valid, 'should reject sprint from idle')
    assertEqual(
        result.reason,
        'cannot_sprint_from_idle',
        'reason should be cannot_sprint_from_idle'
    )
end)

it('REJECTED: sprint when stamina below 20% threshold', function()
    local charId = 'char_sprint_low_stamina'
    StaminaSystem.getOrCreateState(charId, 'player1').stamina = 10 -- 10%
    LocomotionStateMachine.getOrCreateState(charId, 'player1').state = 'walk'
    local result = LocomotionStateMachine.trySprint(charId)
    assertFalse(result.valid, 'should reject sprint with insufficient stamina')
    assertEqual(result.reason, 'sprint_guard_failed', 'reason should be sprint_guard_failed')
end)

it('can stop sprint and return to idle', function()
    local charId = 'char_stop_sprint'
    StaminaSystem.getOrCreateState(charId, 'player1').stamina = 100
    LocomotionStateMachine.getOrCreateState(charId, 'player1').state = 'sprint'
    local result = LocomotionStateMachine.stopSprint(charId)
    assertTrue(result.valid, 'should allow stopping sprint')
    local s = LocomotionStateMachine.getState(charId)
    assertEqual(s.state, 'idle', 'state should return to idle')
    assertFalse(s.isSprinting, 'isSprinting should be false')
end)

it('REJECTED: sprint while stunned', function()
    local charId = 'char_sprint_stunned'
    StaminaSystem.getOrCreateState(charId, 'player1').stamina = 100
    LocomotionStateMachine.getOrCreateState(charId, 'player1').state = 'stunned'
    local result = LocomotionStateMachine.trySprint(charId)
    assertFalse(result.valid, 'should reject sprint while stunned')
    assertEqual(result.reason, 'state_blocked', 'reason should be state_blocked')
end)

it('dodge transition clears sprint flag', function()
    local charId = 'char_dodge_from_sprint'
    StaminaSystem.getOrCreateState(charId, 'player1').stamina = 100
    LocomotionStateMachine.getOrCreateState(charId, 'player1').state = 'sprint'
    LocomotionStateMachine.onDodgeStarted(charId, 'startup')
    local s = LocomotionStateMachine.getState(charId)
    assertEqual(s.state, 'dodgeStartup', 'state should be dodgeStartup')
    assertFalse(s.isSprinting, 'isSprinting should be cleared')
end)

it('canAct = false blocks all locomotion', function()
    local charId = 'char_canact_false'
    StaminaSystem.getOrCreateState(charId, 'player1').stamina = 100
    LocomotionStateMachine.getOrCreateState(charId, 'player1').state = 'walk'
    LocomotionStateMachine.setCanAct(charId, false)
    local result = LocomotionStateMachine.trySprint(charId)
    assertFalse(result.valid, 'should reject sprint when canAct is false')
    assertEqual(result.reason, 'cannot_act', 'reason should be cannot_act')
end)

it('forceTransition overrides guards', function()
    local charId = 'char_force'
    StaminaSystem.getOrCreateState(charId, 'player1').stamina = 5 -- very low
    LocomotionStateMachine.getOrCreateState(charId, 'player1').state = 'walk'
    LocomotionStateMachine.forceTransition(charId, 'sprint')
    local s = LocomotionStateMachine.getState(charId)
    assertEqual(s.state, 'sprint', 'forceTransition should bypass stamina guard')
end)

it('clearState removes character state', function()
    local charId = 'char_clear'
    LocomotionStateMachine.getOrCreateState(charId, 'player1')
    LocomotionStateMachine.clearState(charId)
    assertTrue(LocomotionStateMachine.getState(charId) == nil, 'state should be cleared')
end)

print('\n=== All LocomotionStateMachine tests completed ===\n')

return nil
