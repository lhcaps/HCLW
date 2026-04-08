--[[
    StaminaSystem - Server authoritative stamina management.
    Manages stamina pool, regeneration, and costs for parry/block/dodge.
]]

local Players = game:GetService('Players')

local CombatConfig = require(script.Parent.Parent.Parent.Shared.Config.CombatConfig)
local MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)

export type CharacterStaminaState = {
    characterId: string,
    playerId: string,
    stamina: number,
    maxStamina: number,
    lastUseTime: number,
    isRegenerating: boolean,
}

local StaminaSystem = {}

-- Per-character stamina states
local characterStates: { [string]: CharacterStaminaState } = {}

-- Callbacks
local staminaExhaustedCallbacks: { [string]: (characterId: string) -> () } = {}
local staminaRecoveredCallbacks: { [string]: (characterId: string) -> () } = {}
local staminaChangedCallbacks: { [string]: (characterId: string, newValue: number, maxValue: number) -> () } =
    {}

-- Get or create stamina state
function StaminaSystem.getOrCreateState(
    characterId: string,
    playerId: string
): CharacterStaminaState
    if characterStates[characterId] then
        return characterStates[characterId]
    end

    local state: CharacterStaminaState = {
        characterId = characterId,
        playerId = playerId,
        stamina = CombatConfig.stamina.maxStamina,
        maxStamina = CombatConfig.stamina.maxStamina,
        lastUseTime = 0,
        isRegenerating = true,
    }

    characterStates[characterId] = state
    return state
end

-- Get current stamina
function StaminaSystem.getStamina(characterId: string): number
    local state = characterStates[characterId]
    if not state then
        return CombatConfig.stamina.maxStamina
    end
    return state.stamina
end

-- Check if has enough stamina
function StaminaSystem.hasEnoughStamina(characterId: string, amount: number): boolean
    return StaminaSystem.getStamina(characterId) >= amount
end

-- Consume stamina
function StaminaSystem.consumeStamina(characterId: string, amount: number): boolean
    local state = characterStates[characterId]
    if not state then
        return false
    end

    if state.stamina < amount then
        return false
    end

    state.stamina = state.stamina - amount
    state.lastUseTime = os.clock()
    state.isRegenerating = false

    return true
end

-- Get stamina percent (0-1)
function StaminaSystem.getStaminaPercent(characterId: string): number
    local state = characterStates[characterId]
    if not state then
        return 1
    end
    return state.stamina / state.maxStamina
end

-- Update stamina (called every server tick)
-- deltaTime: time elapsed since last tick in seconds
-- isSprinting: whether the character is currently sprinting (drives drain)
function StaminaSystem.update(deltaTime: number?, isSprinting: boolean?)
    local now = os.clock()
    local dt = deltaTime or (1 / 60)

    for characterId: string, state: CharacterStaminaState in pairs(characterStates) do
        local staminaBefore = state.stamina

        -- Sprint drain: costs stamina per second while sprinting
        if isSprinting == true and state.stamina > 0 then
            local drain = MovementConfig.sprintStaminaCostPerSecond * dt
            state.stamina = math.max(0, state.stamina - drain)
            state.lastUseTime = now
            state.isRegenerating = false
        end

        -- Check if can start regenerating
        local timeSinceUse = now - state.lastUseTime

        if timeSinceUse >= CombatConfig.stamina.regenDelay and not state.isRegenerating then
            state.isRegenerating = true
        end

        -- Regenerate stamina
        if state.isRegenerating and state.stamina < state.maxStamina then
            local previousStamina = state.stamina
            state.stamina =
                math.min(state.maxStamina, state.stamina + CombatConfig.stamina.regenRate * dt)

            -- Fire recovered callback when back to full
            if state.stamina >= state.maxStamina and previousStamina < state.maxStamina then
                for _, callback in pairs(staminaRecoveredCallbacks) do
                    callback(characterId)
                end
            end
        end

        -- Fire exhausted callback when depleted
        if state.stamina <= 0 and staminaBefore > 0 then
            for _, callback in pairs(staminaExhaustedCallbacks) do
                callback(characterId)
            end
        end

        -- Fire changed callback
        if state.stamina ~= staminaBefore then
            for _, callback in pairs(staminaChangedCallbacks) do
                callback(characterId, state.stamina, state.maxStamina)
            end
        end
    end
end

-- Register callback for stamina exhausted
function StaminaSystem.onStaminaExhausted(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    staminaExhaustedCallbacks[hookId] = callback
end

-- Register callback for stamina recovered
function StaminaSystem.onStaminaRecovered(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    staminaRecoveredCallbacks[hookId] = callback
end

-- Register callback for stamina changed (fire every drain/regen tick)
function StaminaSystem.onStaminaChanged(callback: (
    characterId: string,
    newValue: number,
    maxValue: number
) -> ())
    local hookId = tostring(callback)
    staminaChangedCallbacks[hookId] = callback
end

-- Clear state
function StaminaSystem.clearState(characterId: string)
    characterStates[characterId] = nil
end

-- Clean up
Players.PlayerRemoving:Connect(function(player)
    local character = player.Character
    if character then
        StaminaSystem.clearState(character.Name)
    end
end)

return StaminaSystem
