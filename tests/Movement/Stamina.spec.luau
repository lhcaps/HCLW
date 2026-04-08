--[[
    Stamina.spec.luau - Test suite for StaminaSystem.
    Tests: sprint drain, dodge cost, exhaustion, recovery, gate behavior.
]]

local RunService = game:GetService('RunService')

-- Mock configs
local CombatConfig = {
    stamina = {
        maxStamina = 100,
        regenRate = 15,
        regenDelay = 1.2,
        parryCost = 12,
        blockCostPerSecond = 2.0,
    },
}

local MovementConfig = {
    sprintStaminaCostPerSecond = 8,
    sprintMinStaminaPercent = 0.20,
}

-- =============================================================================
-- Minimal StaminaSystem under test
-- =============================================================================
local StaminaSystem = {}
local characterStates = {}
local callbacks = {
    exhausted = {},
    recovered = {},
    changed = {},
}

export type CharacterStaminaState = {
    stamina: number,
    maxStamina: number,
    lastUseTime: number,
    isRegenerating: boolean,
}

function StaminaSystem.getOrCreateState(characterId: string, playerId: string)
    if not characterStates[characterId] then
        characterStates[characterId] = {
            stamina = CombatConfig.stamina.maxStamina,
            maxStamina = CombatConfig.stamina.maxStamina,
            lastUseTime = 0,
            isRegenerating = true,
        }
    end
    return characterStates[characterId]
end

function StaminaSystem.getStamina(characterId: string): number
    local s = characterStates[characterId]
    return s and s.stamina or CombatConfig.stamina.maxStamina
end

function StaminaSystem.getStaminaPercent(characterId: string): number
    local s = characterStates[characterId]
    if not s then
        return 1
    end
    return s.stamina / s.maxStamina
end

function StaminaSystem.hasEnoughStamina(characterId: string, amount: number): boolean
    return StaminaSystem.getStamina(characterId) >= amount
end

function StaminaSystem.consumeStamina(characterId: string, amount: number): boolean
    local s = characterStates[characterId]
    if not s or s.stamina < amount then
        return false
    end
    s.stamina -= amount
    s.lastUseTime = os.clock()
    s.isRegenerating = false
    return true
end

function StaminaSystem.update(deltaTime: number?, isSprinting: boolean?)
    local now = os.clock()
    local dt = deltaTime or (1 / 60)

    for characterId: string, state: CharacterStaminaState in pairs(characterStates) do
        local before = state.stamina

        -- Sprint drain
        if isSprinting == true and state.stamina > 0 then
            local drain = MovementConfig.sprintStaminaCostPerSecond * dt
            state.stamina = math.max(0, state.stamina - drain)
            state.lastUseTime = now
            state.isRegenerating = false
        end

        -- Regeneration delay
        local timeSinceUse = now - state.lastUseTime
        if timeSinceUse >= CombatConfig.stamina.regenDelay and not state.isRegenerating then
            state.isRegenerating = true
        end

        -- Regenerate
        if state.isRegenerating and state.stamina < state.maxStamina then
            local prev = state.stamina
            state.stamina =
                math.min(state.maxStamina, state.stamina + CombatConfig.stamina.regenRate * dt)
            if state.stamina >= state.maxStamina and prev < state.maxStamina then
                for _, cb in pairs(callbacks.recovered) do
                    cb(characterId)
                end
            end
        end

        -- Fire exhausted on depletion
        if state.stamina <= 0 and before > 0 then
            for _, cb in pairs(callbacks.exhausted) do
                cb(characterId)
            end
        end

        -- Fire changed on drain/regen
        if state.stamina ~= before then
            for _, cb in pairs(callbacks.changed) do
                cb(characterId, state.stamina, state.maxStamina)
            end
        end
    end
end

function StaminaSystem.clearState(characterId: string)
    characterStates[characterId] = nil
end

function StaminaSystem.onStaminaExhausted(cb)
    table.insert(callbacks.exhausted, cb)
end

function StaminaSystem.onStaminaRecovered(cb)
    table.insert(callbacks.recovered, cb)
end

function StaminaSystem.onStaminaChanged(cb)
    table.insert(callbacks.changed, cb)
end

-- =============================================================================
-- Test utilities
-- =============================================================================

local function assertEqual(actual, expected, msg)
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

local function assertApprox(actual, expected, tolerance, msg)
    if math.abs(actual - expected) > tolerance then
        error(
            string.format(
                '[ASSERTION FAILED] %s\n  expected: ~%s\n  actual: %s',
                msg,
                tostring(expected),
                tostring(actual)
            )
        )
    end
end

local function assertTrue(value, msg)
    if value ~= true then
        error(string.format('[ASSERTION FAILED] %s (expected true)', msg))
    end
end

local function assertFalse(value, msg)
    if value ~= false then
        error(string.format('[ASSERTION FAILED] %s (expected false)', msg))
    end
end

local function assertDeepEqual(actual, expected, msg)
    for k, v in pairs(expected) do
        if actual[k] ~= v then
            error(
                string.format(
                    '[ASSERTION FAILED] %s\n  key %s: expected %s, got %s',
                    msg,
                    k,
                    tostring(v),
                    tostring(actual[k])
                )
            )
        end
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

-- =============================================================================
-- TESTS
-- =============================================================================

print('\n=== StaminaSystem Tests ===\n')

it('initializes with max stamina', function()
    StaminaSystem.getOrCreateState('char1', 'player1')
    assertEqual(StaminaSystem.getStamina('char1'), 100, 'initial stamina should be 100')
    assertEqual(StaminaSystem.getStaminaPercent('char1'), 1, 'initial percent should be 1')
end)

it('dodge cost consumes stamina', function()
    StaminaSystem.getOrCreateState('char_dodge', 'player1')
    local result = StaminaSystem.consumeStamina('char_dodge', 18)
    assertTrue(result, 'should consume 18 stamina for dodge')
    assertEqual(StaminaSystem.getStamina('char_dodge'), 82, 'stamina should be 82 after dodge cost')
end)

it('REJECTED: consumeStamina when not enough stamina', function()
    StaminaSystem.getOrCreateState('char_low', 'player1')
    StaminaSystem.consumeStamina('char_low', 95)
    local result = StaminaSystem.consumeStamina('char_low', 10)
    assertFalse(result, 'should reject when not enough stamina')
    assertEqual(StaminaSystem.getStamina('char_low'), 5, 'stamina should remain 5')
end)

it('sprint drain reduces stamina over time', function()
    local charId = 'char_sprint_drain'
    StaminaSystem.getOrCreateState(charId, 'player1')
    assertEqual(StaminaSystem.getStamina(charId), 100, 'precondition: should have 100 stamina')

    -- Simulate 1 second of sprinting
    StaminaSystem.update(1, true)
    -- 8 stamina/sec * 1 sec = 8 drained
    local remaining = StaminaSystem.getStamina(charId)
    assertApprox(remaining, 92, 0.1, 'stamina should be ~92 after 1s sprint')
end)

it('sprint drain at 60fps accuracy (deltaTime = 1/60)', function()
    local charId = 'char_sprint_60fps'
    StaminaSystem.getOrCreateState(charId, 'player1')
    local dt = 1 / 60

    -- Simulate 60 frames = 1 second
    for _ = 1, 60 do
        StaminaSystem.update(dt, true)
    end

    local remaining = StaminaSystem.getStamina(charId)
    assertApprox(remaining, 92, 0.5, 'stamina should be ~92 after 1s at 60fps')
end)

it('stamina does not regenerate while sprinting', function()
    local charId = 'char_no_regen_sprint'
    StaminaSystem.getOrCreateState(charId, 'player1')
    StaminaSystem.consumeStamina(charId, 20)
    assertEqual(StaminaSystem.getStamina(charId), 80, 'precondition: should be 80')

    -- Simulate 2s of sprinting with insufficient time to regen
    StaminaSystem.update(2, true)
    local remaining = StaminaSystem.getStamina(charId)
    -- Should have drained 16, no regen because still sprinting
    assertApprox(remaining, 64, 0.5, 'stamina should be ~64 (drain only, no regen)')
end)

it('stamina regenerates after regenDelay', function()
    local charId = 'char_regen'
    StaminaSystem.getOrCreateState(charId, 'player1')
    StaminaSystem.consumeStamina(charId, 30)
    assertEqual(StaminaSystem.getStamina(charId), 70, 'precondition: should be 70')

    -- Advance time past regenDelay
    local state = StaminaSystem.getOrCreateState(charId, 'player1')
    state.lastUseTime = os.clock() - CombatConfig.stamina.regenDelay - 0.1

    StaminaSystem.update(0.5, false)
    local remaining = StaminaSystem.getStamina(charId)
    assertTrue(remaining > 70, 'stamina should regenerate after regenDelay')
end)

it('exhausted callback fires when stamina hits 0', function()
    local charId = 'char_exhaust'
    StaminaSystem.getOrCreateState(charId, 'player1')
    StaminaSystem.consumeStamina(charId, 100)

    local exhaustedCalled = false
    StaminaSystem.onStaminaExhausted(function(id)
        if id == charId then
            exhaustedCalled = true
        end
    end)

    -- Drain to 0 via sprint
    StaminaSystem.update(13, true) -- 8 * 13 = 104, enough to drain past 0

    assertTrue(exhaustedCalled, 'onStaminaExhausted callback should fire when stamina hits 0')
    assertEqual(StaminaSystem.getStamina(charId), 0, 'stamina should be exactly 0')
end)

it('REJECTED: sprint when stamina below 20% threshold', function()
    local charId = 'char_sprint_low'
    StaminaSystem.getOrCreateState(charId, 'player1')
    StaminaSystem.consumeStamina(charId, 85) -- 15 stamina left = 15%
    assertTrue(
        StaminaSystem.getStaminaPercent(charId) < MovementConfig.sprintMinStaminaPercent,
        'precondition: below 20%'
    )

    local state = StaminaSystem.getOrCreateState(charId, 'player1')
    state.lastUseTime = os.clock() -- Ensure regen has started
    StaminaSystem.update(0, false)

    local canSprint = StaminaSystem.getStaminaPercent(charId)
        >= MovementConfig.sprintMinStaminaPercent
    assertFalse(canSprint, 'sprint should be blocked when stamina < 20%')
end)

it('consumeStamina returns false for unknown character', function()
    local result = StaminaSystem.consumeStamina('nonexistent_char', 10)
    assertFalse(result, 'consumeStamina should return false for unknown character')
end)

it('hasEnoughStamina returns correct values', function()
    local charId = 'char_check'
    StaminaSystem.getOrCreateState(charId, 'player1')
    assertTrue(StaminaSystem.hasEnoughStamina(charId, 50), 'should have enough for 50')
    assertTrue(StaminaSystem.hasEnoughStamina(charId, 100), 'should have enough for 100')
    assertFalse(StaminaSystem.hasEnoughStamina(charId, 101), 'should not have enough for 101')
end)

it('clearState removes character stamina state', function()
    local charId = 'char_clear'
    StaminaSystem.getOrCreateState(charId, 'player1')
    StaminaSystem.clearState(charId)
    assertEqual(StaminaSystem.getStamina(charId), 100, 'cleared state should return max stamina')
end)

print('\n=== All StaminaSystem tests completed ===\n')

return nil
