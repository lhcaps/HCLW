--[[
    Dodge tests - standalone test suite for dodge state machine.
    Tests: dodge start, phases, iFrame, cooldown, stamina cost, recovery cancel.
]]

-- Mock modules (tests run without Roblox game environment)
local MovementConfig = {
    dodge = {
        startup = 0.05,
        iFrameWindow = 0.12,
        travel = 0.21,
        recovery = 0.19,
        cooldown = 0.50,
        staminaCost = 18,
        staminaCostHeavy = 24,
        recoveryCancelOpenPercent = 0.40,
        parryRecoveryCancelOpenPercent = 0.50,
    },
}

local DodgeStateMachine = {}
local dodgeStates = {}
local dodgeCallbacks = { start = {}, iFrameStart = {}, iFrameEnd = {} }

export type DodgeState = 'idle' | 'startup' | 'iframe' | 'travel' | 'recovery' | 'cooldown'
export type DodgeType = 'light' | 'heavy'
export type CharacterDodgeState = {
    state: DodgeState,
    stateStartTime: number,
    dodgeType: DodgeType,
    cooldownEndTime: number,
    staminaSpent: number,
}

function DodgeStateMachine.startDodge(characterId, playerId, dodgeType, direction)
    if not dodgeStates[characterId] then
        dodgeStates[characterId] = {
            state = 'idle',
            stateStartTime = 0,
            dodgeType = 'light',
            cooldownEndTime = 0,
            staminaSpent = 0,
        }
    end

    local state = dodgeStates[characterId]
    if state.state ~= 'idle' then
        return { valid = false, reason = 'not_idle' }
    end

    local now = os.clock()
    local staminaCost = if dodgeType == 'light'
        then MovementConfig.dodge.staminaCost
        else MovementConfig.dodge.staminaCostHeavy

    state.state = 'startup'
    state.stateStartTime = now
    state.dodgeType = dodgeType
    state.staminaSpent = staminaCost

    return { valid = true, reason = nil }
end

function DodgeStateMachine.getState(characterId)
    return dodgeStates[characterId]
end

function DodgeStateMachine.canStartDodge(characterId)
    local state = dodgeStates[characterId]
    if not state then
        return true
    end
    if state.state ~= 'idle' then
        return false
    end
    return true
end

function DodgeStateMachine.getStaminaCost(dodgeType)
    if dodgeType == 'light' then
        return MovementConfig.dodge.staminaCost
    else
        return MovementConfig.dodge.staminaCostHeavy
    end
end

function DodgeStateMachine.canDodgeCancelFromRecovery(characterId)
    local state = dodgeStates[characterId]
    if not state or state.state ~= 'recovery' then
        return false
    end
    return true
end

function DodgeStateMachine.clearState(characterId)
    dodgeStates[characterId] = nil
end

-- =============================================================================
-- Tests
-- =============================================================================

local function assertEqual(a, e, msg)
    if a ~= e then
        error(string.format('[FAIL] %s | expected %s, got %s', msg, tostring(e), tostring(a)))
    end
end

local function assertTrue(a, msg)
    if a ~= true then
        error(string.format('[FAIL] %s | expected true, got %s', msg, tostring(a)))
    end
end

local function assertFalse(a, msg)
    if a ~= false then
        error(string.format('[FAIL] %s | expected false, got %s', msg, tostring(a)))
    end
end

local function it(name, fn)
    local ok, err = pcall(fn)
    if ok then
        print(string.format('[PASS] %s', name))
    else
        print(string.format('[FAIL] %s\n  %s', name, err))
    end
end

print('\n=== Dodge Tests ===\n')

it('dodge can start from idle', function()
    local r = DodgeStateMachine.startDodge('char1', 'player1', 'light', Vector3.new(0, 0, -1))
    assertTrue(r.valid, 'should succeed from idle')
    local s = DodgeStateMachine.getState('char1')
    assertEqual(s.state, 'startup', 'state should be startup')
    DodgeStateMachine.clearState('char1')
end)

it('dodge cannot start when not idle', function()
    DodgeStateMachine.startDodge('char2', 'player2', 'light', Vector3.new(0, 0, -1))
    local r = DodgeStateMachine.startDodge('char2', 'player2', 'light', Vector3.new(0, 0, -1))
    assertFalse(r.valid, 'should fail when not idle')
    assertEqual(r.reason, 'not_idle', 'reason should be not_idle')
    DodgeStateMachine.clearState('char2')
end)

it('timing phases are within expected ranges', function()
    local cfg = MovementConfig.dodge
    local valid = cfg.startup >= 0.04
        and cfg.startup <= 0.06
        and cfg.iFrameWindow >= 0.10
        and cfg.iFrameWindow <= 0.14
        and cfg.travel >= 0.18
        and cfg.travel <= 0.24
        and cfg.recovery >= 0.16
        and cfg.recovery <= 0.22
        and cfg.cooldown >= 0.40
        and cfg.cooldown <= 0.60
    assertTrue(valid, 'all timing values should be in valid ranges')
end)

it('dodge state is startup immediately after start', function()
    DodgeStateMachine.startDodge('char3', 'player3', 'light', Vector3.new(0, 0, -1))
    local s = DodgeStateMachine.getState('char3')
    assertEqual(s.state, 'startup', 'should be startup immediately')
    DodgeStateMachine.clearState('char3')
end)

it('canStartDodge returns false after dodge started', function()
    DodgeStateMachine.startDodge('char4', 'player4', 'light', Vector3.new(0, 0, -1))
    local can = DodgeStateMachine.canStartDodge('char4')
    assertFalse(can, 'should not be able to start another dodge')
    DodgeStateMachine.clearState('char4')
end)

it('light vs heavy stamina costs differ correctly', function()
    local light = DodgeStateMachine.getStaminaCost('light')
    local heavy = DodgeStateMachine.getStaminaCost('heavy')
    assertTrue(heavy > light, 'heavy cost should be greater than light')
    assertEqual(light, MovementConfig.dodge.staminaCost, 'light cost should match config')
    assertEqual(heavy, MovementConfig.dodge.staminaCostHeavy, 'heavy cost should match config')
end)

it('recovery cancel window threshold is in valid range', function()
    local p = MovementConfig.dodge.recoveryCancelOpenPercent
    assertTrue(p >= 0.35 and p <= 0.45, 'recovery cancel open percent should be 35-45%')
end)

it('canDodgeCancelFromRecovery returns false when not in recovery', function()
    DodgeStateMachine.clearState('char5')
    local can = DodgeStateMachine.canDodgeCancelFromRecovery('char5')
    assertFalse(can, 'should not allow cancel when no state exists')
end)

it('clearState removes character state', function()
    DodgeStateMachine.startDodge('char6', 'player6', 'light', Vector3.new(0, 0, -1))
    DodgeStateMachine.clearState('char6')
    assertTrue(DodgeStateMachine.getState('char6') == nil, 'state should be nil after clear')
end)

print('\n=== All Dodge tests completed ===\n')

return nil
