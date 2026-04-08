--[[
    Attack Timeline tests.
    Tests for state machine, weapon config, and timeline logic.
]]

local WeaponConfig = require(script.Parent.Parent.src.shared.Config.WeaponConfig)

local AttackTimelineTests = {}

function AttackTimelineTests.runAll()
    print('[Attack Timeline Tests] Starting...')

    local passed = 0
    local failed = 0

    -- Test weapon config exists
    local test1 = AttackTimelineTests.testWeaponConfigExists()
    if test1 then
        passed += 1
        print('  [PASS] Weapon config exists')
    else
        failed += 1
        print('  [FAIL] Weapon config exists')
    end

    -- Test sword_basic attack timing
    local test2 = AttackTimelineTests.testSwordBasicTiming()
    if test2 then
        passed += 1
        print('  [PASS] Sword basic timing')
    else
        failed += 1
        print('  [FAIL] Sword basic timing')
    end

    -- Test greatsword timing (slower)
    local test3 = AttackTimelineTests.testGreatswordTiming()
    if test3 then
        passed += 1
        print('  [PASS] Greatsword timing')
    else
        failed += 1
        print('  [FAIL] Greatsword timing')
    end

    -- Test fist timing (faster)
    local test4 = AttackTimelineTests.testFistTiming()
    if test4 then
        passed += 1
        print('  [PASS] Fist timing')
    else
        failed += 1
        print('  [FAIL] Fist timing')
    end

    -- Test hit frame window
    local test5 = AttackTimelineTests.testHitFrameWindow()
    if test5 then
        passed += 1
        print('  [PASS] Hit frame window')
    else
        failed += 1
        print('  [FAIL] Hit frame window')
    end

    -- Test combo windows
    local test6 = AttackTimelineTests.testComboWindows()
    if test6 then
        passed += 1
        print('  [PASS] Combo windows')
    else
        failed += 1
        print('  [FAIL] Combo windows')
    end

    -- Test weapon feel differentiation
    local test7 = AttackTimelineTests.testWeaponFeelDifferentiation()
    if test7 then
        passed += 1
        print('  [PASS] Weapon feel differentiation')
    else
        failed += 1
        print('  [FAIL] Weapon feel differentiation')
    end

    -- Test attack phase structure
    local test8 = AttackTimelineTests.testAttackPhaseStructure()
    if test8 then
        passed += 1
        print('  [PASS] Attack phase structure')
    else
        failed += 1
        print('  [FAIL] Attack phase structure')
    end

    print(string.format('[Attack Timeline Tests] Completed: %d passed, %d failed', passed, failed))
    return failed == 0
end

function AttackTimelineTests.testWeaponConfigExists()
    return WeaponConfig.sword_basic ~= nil
        and WeaponConfig.sword_heavy ~= nil
        and WeaponConfig.axe_basic ~= nil
        and WeaponConfig.fist_basic ~= nil
end

function AttackTimelineTests.testSwordBasicTiming()
    local weapon = WeaponConfig.sword_basic
    if not weapon then
        return false
    end

    local attack = weapon.attack

    -- Check total duration matches sum of phases
    local expectedTotal = attack.windup.duration + attack.active.duration + attack.recovery.duration
    local hasCooldown = attack.cooldown ~= nil

    return math.abs(attack.totalDuration - expectedTotal) < 0.01 and hasCooldown
end

function AttackTimelineTests.testGreatswordTiming()
    local weapon = WeaponConfig.sword_heavy
    if not weapon then
        return false
    end

    local attack = weapon.attack

    -- Greatsword should be slower than basic sword
    local sword = WeaponConfig.sword_basic
    if not sword then
        return false
    end

    return attack.totalDuration > sword.attack.totalDuration
end

function AttackTimelineTests.testFistTiming()
    local weapon = WeaponConfig.fist_basic
    if not weapon then
        return false
    end

    local attack = weapon.attack

    -- Fist should be fastest weapon
    local sword = WeaponConfig.sword_basic
    if not sword then
        return false
    end

    return attack.totalDuration < sword.attack.totalDuration
end

function AttackTimelineTests.testHitFrameWindow()
    local weapon = WeaponConfig.sword_basic
    if not weapon then
        return false
    end

    local attack = weapon.attack

    -- Hit frame should be within active window
    local hitFrameValid = attack.active.hitFrameStart >= 0
        and attack.active.hitFrameEnd <= attack.active.duration
        and attack.active.hitFrameStart < attack.active.hitFrameEnd

    -- Hit frame should be marked
    local hasHitFrame = attack.active.hitboxActive == true

    return hitFrameValid and hasHitFrame
end

function AttackTimelineTests.testComboWindows()
    local weapon = WeaponConfig.sword_basic
    if not weapon then
        return false
    end

    local attack = weapon.attack

    -- Should have combo windows
    local hasComboWindows = #attack.comboWindows > 0

    -- Combo windows should be during recovery phase
    local recoveryStart = weapon.attack.windup.duration + weapon.attack.active.duration
    local allInRecovery = true
    for _, windowStart in ipairs(attack.comboWindows) do
        if windowStart < recoveryStart then
            allInRecovery = false
        end
    end

    return hasComboWindows and allInRecovery
end

function AttackTimelineTests.testWeaponFeelDifferentiation()
    -- Compare sword vs greatsword feel
    local sword = WeaponConfig.sword_basic
    local greatsword = WeaponConfig.sword_heavy

    if not sword or not greatsword then
        return false
    end

    -- They should have different timings
    local differentSpeed = sword.attack.totalDuration ~= greatsword.attack.totalDuration

    -- They should have different damage
    local differentDamage = sword.baseDamage ~= greatsword.baseDamage

    -- They should have different posture damage
    local differentPosture = sword.postureDamage ~= greatsword.postureDamage

    -- They should have different range
    local differentRange = sword.range ~= greatsword.range

    return differentSpeed and differentDamage and differentPosture and differentRange
end

function AttackTimelineTests.testAttackPhaseStructure()
    local weapon = WeaponConfig.sword_basic
    if not weapon then
        return false
    end

    local attack = weapon.attack

    -- All phases should exist
    local hasWindup = attack.windup ~= nil
    local hasActive = attack.active ~= nil
    local hasRecovery = attack.recovery ~= nil
    local hasCooldown = attack.cooldown ~= nil

    -- All phases should have required fields
    local phasesValid = hasWindup
        and attack.windup.duration ~= nil
        and attack.windup.hitboxActive ~= nil
        and hasActive
        and attack.active.duration ~= nil
        and attack.active.hitFrameStart ~= nil
        and attack.active.hitFrameEnd ~= nil
        and hasRecovery
        and attack.recovery.duration ~= nil
        and attack.recovery.hitboxActive ~= nil
        and hasCooldown
        and attack.cooldown.duration ~= nil
        and attack.cooldown.canQueueNext ~= nil

    -- Windup should not have hitbox
    local windupCorrect = attack.windup.hitboxActive == false

    -- Active should have hitbox
    local activeCorrect = attack.active.hitboxActive == true

    -- Recovery should not have hitbox
    local recoveryCorrect = attack.recovery.hitboxActive == false

    return phasesValid and windupCorrect and activeCorrect and recoveryCorrect
end

return AttackTimelineTests
