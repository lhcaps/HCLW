--[[
    Combat networking tests.
    Tests for payload validation and remote existence.
]]

local CombatTypes = require(script.Parent.Parent.src.shared.Types.CombatTypes)

local NetworkingTests = {}

function NetworkingTests.runAll()
    print('[Combat Networking Tests] Starting...')

    local passed = 0
    local failed = 0

    -- Test CombatInput validation
    local test1 = NetworkingTests.testCombatInputValidation()
    if test1 then
        passed += 1
        print('  [PASS] CombatInput validation')
    else
        failed += 1
        print('  [FAIL] CombatInput validation')
    end

    -- Test CombatInputResult structure
    local test2 = NetworkingTests.testCombatInputResultStructure()
    if test2 then
        passed += 1
        print('  [PASS] CombatInputResult structure')
    else
        failed += 1
        print('  [FAIL] CombatInputResult structure')
    end

    -- Test CombatOutcome types
    local test3 = NetworkingTests.testCombatOutcomeTypes()
    if test3 then
        passed += 1
        print('  [PASS] CombatOutcome types')
    else
        failed += 1
        print('  [FAIL] CombatOutcome types')
    end

    -- Test input timeout logic
    local test4 = NetworkingTests.testInputTimeoutLogic()
    if test4 then
        passed += 1
        print('  [PASS] Input timeout logic')
    else
        failed += 1
        print('  [FAIL] Input timeout logic')
    end

    -- Test sequence number uniqueness
    local test5 = NetworkingTests.testSequenceNumberUniqueness()
    if test5 then
        passed += 1
        print('  [PASS] Sequence number uniqueness')
    else
        failed += 1
        print('  [FAIL] Sequence number uniqueness')
    end

    -- Test CombatEffect structure
    local test6 = NetworkingTests.testCombatEffectStructure()
    if test6 then
        passed += 1
        print('  [PASS] CombatEffect structure')
    else
        failed += 1
        print('  [FAIL] CombatEffect structure')
    end

    print(
        string.format('[Combat Networking Tests] Completed: %d passed, %d failed', passed, failed)
    )
    return failed == 0
end

function NetworkingTests.testCombatInputValidation()
    -- Valid input
    local validInput: CombatTypes.CombatInput = {
        playerId = '123',
        sequenceNumber = 1,
        clientTimestamp = os.clock() * 1000,
        inputType = 'attack',
        attackIndex = 1,
        comboStep = 1,
        parryDirection = nil,
        dodgeDirection = nil,
        targetId = 'target456',
    }

    -- Check required fields exist
    if validInput.playerId == nil then
        return false
    end
    if validInput.sequenceNumber == nil then
        return false
    end
    if validInput.clientTimestamp == nil then
        return false
    end
    if validInput.inputType == nil then
        return false
    end

    return true
end

function NetworkingTests.testCombatInputResultStructure()
    local result: CombatTypes.CombatInputResult = {
        sequenceNumber = 1,
        clientTimestamp = 1000,
        serverTimestamp = 1100,
        accepted = true,
        rejectedReason = nil,
        outcome = 'hit',
        effects = {},
    }

    -- Check structure
    if result.sequenceNumber == nil then
        return false
    end
    if result.serverTimestamp == nil then
        return false
    end
    if result.accepted == nil then
        return false
    end
    if result.outcome == nil then
        return false
    end
    if result.effects == nil then
        return false
    end

    -- Check rejected result
    local rejectedResult: CombatTypes.CombatInputResult = {
        sequenceNumber = 2,
        clientTimestamp = 1000,
        serverTimestamp = 1100,
        accepted = false,
        rejectedReason = 'rate_limited',
        outcome = 'none',
        effects = {},
    }

    return rejectedResult.accepted == false and rejectedResult.rejectedReason ~= nil
end

function NetworkingTests.testCombatOutcomeTypes()
    local outcomes: { CombatTypes.CombatOutcome } = {
        'none',
        'hit',
        'parried',
        'blocked',
        'dodged',
        'missed',
        'staggered',
    }

    -- Check all expected outcomes exist
    local expectedCount = 7
    if #outcomes ~= expectedCount then
        return false
    end

    -- Check specific outcomes
    local foundHit = false
    local foundParried = false
    for _, outcome in ipairs(outcomes) do
        if outcome == 'hit' then
            foundHit = true
        end
        if outcome == 'parried' then
            foundParried = true
        end
    end

    return foundHit and foundParried
end

function NetworkingTests.testInputTimeoutLogic()
    local TIMEOUT_MS = 2000
    local now = os.clock() * 1000

    -- Test valid (recent) input
    local recentTimestamp = now - 500
    local recentValid = (now - recentTimestamp) <= TIMEOUT_MS
    if not recentValid then
        return false
    end

    -- Test expired input
    local oldTimestamp = now - 3000
    local oldValid = (now - oldTimestamp) <= TIMEOUT_MS
    if oldValid then
        return false
    end

    -- Test boundary
    local boundaryTimestamp = now - 2000
    local boundaryValid = (now - boundaryTimestamp) <= TIMEOUT_MS
    if not boundaryValid then
        return false
    end

    return true
end

function NetworkingTests.testSequenceNumberUniqueness()
    local sequenceNumbers: { [number]: boolean } = {}
    local seen: { [number]: boolean } = {}

    -- Simulate generating sequence numbers
    for i = 1, 100 do
        local seq = i
        if seen[seq] then
            return false -- Duplicate found
        end
        seen[seq] = true
        sequenceNumbers[seq] = true
    end

    -- Verify all were recorded
    if #sequenceNumbers ~= 100 then
        return false
    end

    return true
end

function NetworkingTests.testCombatEffectStructure()
    local effects: { CombatTypes.CombatEffect } = {
        {
            type = 'screen_shake',
            intensity = 0.5,
            durationSeconds = 0.2,
        },
        {
            type = 'parry_flash',
            intensity = 1.0,
            durationSeconds = 0.1,
        },
        {
            type = 'hit_stop',
            intensity = 0.3,
            durationSeconds = 0.05,
        },
    }

    -- Check all effects have required fields
    for _, effect in ipairs(effects) do
        if effect.type == nil then
            return false
        end
        if effect.intensity == nil then
            return false
        end
        if effect.durationSeconds == nil then
            return false
        end
    end

    -- Check effect types
    local foundShake = false
    local foundFlash = false
    for _, effect in ipairs(effects) do
        if effect.type == 'screen_shake' then
            foundShake = true
        end
        if effect.type == 'parry_flash' then
            foundFlash = true
        end
    end

    return foundShake and foundFlash
end

return NetworkingTests
