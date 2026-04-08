--[[
    Posture tests.
    Tests for posture system and stagger/guard break.
]]

local PostureSystem = require(script.Parent.Parent.src.server.Systems.PostureSystem)
local CombatConfig = require(script.Parent.Parent.src / shared / Config / CombatConfig)

local PostureTests = {}

function PostureTests.runAll()
    print('[Posture Tests] Starting...')

    local passed = 0
    local failed = 0

    -- Test posture state creation
    local test1 = PostureTests.testPostureStateCreation()
    if test1 then
        passed += 1
        print('  [PASS] Posture state creation')
    else
        failed += 1
        print('  [FAIL] Posture state creation')
    end

    -- Test posture damage
    local test2 = PostureTests.testPostureDamage()
    if test2 then
        passed += 1
        print('  [PASS] Posture damage')
    else
        failed += 1
        print('  [FAIL] Posture damage')
    end

    -- Test stagger trigger
    local test3 = PostureTests.testStaggerTrigger()
    if test3 then
        passed += 1
        print('  [PASS] Stagger trigger')
    else
        failed += 1
        print('  [FAIL] Stagger trigger')
    end

    -- Test stagger duration
    local test4 = PostureTests.testStaggerDuration()
    if test4 then
        passed += 1
        print('  [PASS] Stagger duration')
    else
        failed += 1
        print('  [FAIL] Stagger duration')
    end

    -- Test canAct during stagger
    local test5 = PostureTests.testCannotActDuringStagger()
    if test5 then
        passed += 1
        print('  [PASS] Cannot act during stagger')
    else
        failed += 1
        print('  [FAIL] Cannot act during stagger')
    end

    -- Test posture regeneration
    local test6 = PostureTests.testPostureRegeneration()
    if test6 then
        passed += 1
        print('  [PASS] Posture regeneration')
    else
        failed += 1
        print('  [FAIL] Posture regeneration')
    end

    print(string.format('[Posture Tests] Completed: %d passed, %d failed', passed, failed))
    return failed == 0
end

function PostureTests.testPostureStateCreation()
    local state = PostureSystem.getOrCreateState('char1', 'player1', 'sword_basic')
    return state ~= nil and state.posture > 0
end

function PostureTests.testPostureDamage()
    local state = PostureSystem.getOrCreateState('char2', 'player2', 'sword_basic')
    local initialPosture = state.posture

    local result = PostureSystem.applyPostureDamage('char2', 30)

    local damageApplied = result.actualDamage > 0
    local postureReduced = state.posture < initialPosture

    PostureSystem.clearState('char2')

    return damageApplied and postureReduced
end

function PostureTests.testStaggerTrigger()
    local state = PostureSystem.getOrCreateState('char3', 'player3', 'sword_basic')

    -- Damage until stagger
    local result = PostureSystem.applyPostureDamage('char3', state.maxPosture)

    local triggeredStagger = result.triggeredStagger
    local currentState = state.state == 'staggered'

    PostureSystem.clearState('char3')

    return triggeredStagger and currentState
end

function PostureTests.testStaggerDuration()
    local config = CombatConfig.stagger
    return config.duration > 0 and config.canAct == false
end

function PostureTests.testCannotActDuringStagger()
    local state = PostureSystem.getOrCreateState('char4', 'player4', 'sword_basic')

    -- Trigger stagger
    PostureSystem.applyPostureDamage('char4', state.maxPosture)

    local canAct = PostureSystem.canAct('char4')

    PostureSystem.clearState('char4')

    return canAct == false
end

function PostureTests.testPostureRegeneration()
    local config = CombatConfig.stamina
    local regenDelayValid = config.regenDelay > 0

    -- Check recovery rate is defined
    local state = PostureSystem.getOrCreateState('char5', 'player5', 'sword_basic')
    local hasRecoveryRate = state.postureRecoveryRate ~= nil

    PostureSystem.clearState('char5')

    return regenDelayValid and hasRecoveryRate
end

return PostureTests
