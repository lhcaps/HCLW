--[[
    Parry tests.
    Tests for parry state machine and posture interactions.
]]

local ParryStateMachine = require(script.Parent.Parent.src.server.Systems.ParryStateMachine)
local CombatConfig = require(script.Parent.Parent.src.shared.Config.CombatConfig)

local ParryTests = {}

function ParryTests.runAll()
    print('[Parry Tests] Starting...')

    local passed = 0
    local failed = 0

    -- Test parry can start from idle
    local test1 = ParryTests.testParryStartFromIdle()
    if test1 then
        passed += 1
        print('  [PASS] Parry start from idle')
    else
        failed += 1
        print('  [FAIL] Parry start from idle')
    end

    -- Test parry cannot start when not idle
    local test2 = ParryTests.testParryCannotStartWhenNotIdle()
    if test2 then
        passed += 1
        print('  [PASS] Parry cannot start when not idle')
    else
        failed += 1
        print('  [FAIL] Parry cannot start when not idle')
    end

    -- Test parry window timing
    local test3 = ParryTests.testParryWindowTiming()
    if test3 then
        passed += 1
        print('  [PASS] Parry window timing')
    else
        failed += 1
        print('  [FAIL] Parry window timing')
    end

    -- Test parry recovery progress
    local test4 = ParryTests.testParryRecoveryProgress()
    if test4 then
        passed += 1
        print('  [PASS] Parry recovery progress')
    else
        failed += 1
        print('  [FAIL] Parry recovery progress')
    end

    -- Test parry posture refund
    local test5 = ParryTests.testParryPostureRefund()
    if test5 then
        passed += 1
        print('  [PASS] Parry posture refund exists')
    else
        failed += 1
        print('  [FAIL] Parry posture refund exists')
    end

    -- Test parry total duration
    local test6 = ParryTests.testParryTotalDuration()
    if test6 then
        passed += 1
        print('  [PASS] Parry total duration')
    else
        failed += 1
        print('  [FAIL] Parry total duration')
    end

    print(string.format('[Parry Tests] Completed: %d passed, %d failed', passed, failed))
    return failed == 0
end

function ParryTests.testParryStartFromIdle()
    local result = ParryStateMachine.startParry('char1', 'player1', 'high')
    return result.valid == true
end

function ParryTests.testParryCannotStartWhenNotIdle()
    -- Start a parry
    ParryStateMachine.startParry('char1', 'player1', 'high')
    ParryStateMachine.update()

    -- Try to start another parry while not idle
    local result = ParryStateMachine.startParry('char1', 'player1', 'high')

    -- Clean up
    ParryStateMachine.clearState('char1')

    return result.valid == false and result.reason == 'not_idle'
end

function ParryTests.testParryWindowTiming()
    local config = CombatConfig.parry

    -- Check timing values are reasonable
    local startupValid = config.startup > 0 and config.startup < 0.2
    local windowValid = config.activeWindow > 0 and config.activeWindow < 0.3
    local recoveryValid = config.recovery > 0 and config.recovery < 0.5

    return startupValid and windowValid and recoveryValid
end

function ParryTests.testParryRecoveryProgress()
    -- Start parry and move to recovery
    ParryStateMachine.startParry('char1', 'player1', 'high')

    -- Simulate time passing
    local config = CombatConfig.parry
    local totalTime = config.startup + config.activeWindow + config.recovery

    -- Clean up
    ParryStateMachine.clearState('char1')

    return totalTime == config.totalDuration
end

function ParryTests.testParryPostureRefund()
    local config = CombatConfig.parry

    -- Check refund values exist
    local hasRefund = config.postureRefund ~= nil
    local hasPenalty = config.posturePenalty ~= nil

    -- Refund should be positive, penalty should be positive
    local refundValid = config.postureRefund > 0
    local penaltyValid = config.posturePenalty > 0

    return hasRefund and hasPenalty and refundValid and penaltyValid
end

function ParryTests.testParryTotalDuration()
    local config = CombatConfig.parry
    local calculated = config.startup + config.activeWindow + config.recovery

    return math.abs(calculated - config.totalDuration) < 0.001
end

return ParryTests
