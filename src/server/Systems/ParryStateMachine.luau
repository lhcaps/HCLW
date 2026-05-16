--[[
    ParryStateMachine - Server authoritative parry system.
    Manages parry states: idle -> startup -> active -> recovery -> idle.
    Server validates all parry outcomes.
]]

local Players = if game then game:GetService('Players') else nil

local CombatConfig = require(script.Parent.Parent.Parent.Shared.Config.CombatConfig)
local MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)

export type ParryState = 'idle' | 'startup' | 'active' | 'recovery'

export type CharacterParryState = {
    characterId: string,
    playerId: string,
    state: ParryState,
    stateStartTime: number,
    direction: 'left' | 'right' | 'high' | 'low',
    isInParryWindow: boolean,
    lastParryTime: number,
    successfulParries: number,
}

local ParryStateMachine = {}

-- Per-character parry states
local characterStates: { [string]: CharacterParryState } = {}

-- Callbacks for parry events
local parrySuccessCallbacks: { [string]: (characterId: string, targetId: string) -> () } = {}
local parryFailCallbacks: { [string]: (characterId: string) -> () } = {}

-- Get or create parry state for character
function ParryStateMachine.getOrCreateState(
    characterId: string,
    playerId: string
): CharacterParryState
    if characterStates[characterId] then
        return characterStates[characterId]
    end

    local state: CharacterParryState = {
        characterId = characterId,
        playerId = playerId,
        state = 'idle',
        stateStartTime = 0,
        direction = 'high',
        isInParryWindow = false,
        lastParryTime = 0,
        successfulParries = 0,
    }

    characterStates[characterId] = state
    return state
end

-- Get current parry state
function ParryStateMachine.getState(characterId: string): CharacterParryState?
    return characterStates[characterId]
end

-- Start parry attempt
function ParryStateMachine.startParry(
    characterId: string,
    playerId: string,
    direction: 'left' | 'right' | 'high' | 'low'
): { valid: boolean, reason: string? }
    local state = ParryStateMachine.getOrCreateState(characterId, playerId)
    local now = os.clock()

    -- Cannot start parry if not idle
    if state.state ~= 'idle' then
        return { valid = false, reason = 'not_idle' }
    end

    -- Start parry
    state.state = 'startup'
    state.stateStartTime = now
    state.direction = direction
    state.isInParryWindow = false

    return { valid = true, reason = nil }
end

-- Update parry state (called every server tick)
function ParryStateMachine.update()
    local now = os.clock()

    for _: string, state: CharacterParryState in pairs(characterStates) do
        if state.state == 'idle' then
            -- Nothing to do
            continue
        elseif state.state == 'startup' then
            local elapsed = now - state.stateStartTime
            if elapsed >= CombatConfig.parry.startup then
                -- Transition to active
                state.state = 'active'
                state.stateStartTime = now
                state.isInParryWindow = true
            end
        elseif state.state == 'active' then
            local elapsed = now - state.stateStartTime

            -- Still in parry window
            if elapsed < CombatConfig.parry.activeWindow then
                state.isInParryWindow = true
            else
                -- Transition to recovery
                state.state = 'recovery'
                state.stateStartTime = now
                state.isInParryWindow = false
            end
        elseif state.state == 'recovery' then
            local elapsed = now - state.stateStartTime
            if elapsed >= CombatConfig.parry.recovery then
                -- Back to idle
                state.state = 'idle'
                state.isInParryWindow = false
            end
        end
    end
end

-- Check if character is in parry window
function ParryStateMachine.isInParryWindow(characterId: string): boolean
    local state = characterStates[characterId]
    if not state then
        return false
    end
    return state.isInParryWindow and state.state == 'active'
end

-- Register callback for parry success
function ParryStateMachine.onParrySuccess(callback: (characterId: string, targetId: string) -> ())
    local hookId = tostring(callback)
    parrySuccessCallbacks[hookId] = callback
end

-- Register callback for parry fail (whiff)
function ParryStateMachine.onParryFail(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    parryFailCallbacks[hookId] = callback
end

-- Called when parry succeeds (from hit detection)
function ParryStateMachine.onParryHit(characterId: string, targetId: string)
    local state = characterStates[characterId]
    if not state then
        return
    end

    state.successfulParries += 1
    state.lastParryTime = os.clock()

    -- Fire callbacks
    for _, callback in pairs(parrySuccessCallbacks) do
        callback(characterId, targetId)
    end
end

-- Called when parry whiffs
function ParryStateMachine.onParryWhiff(characterId: string)
    local state = characterStates[characterId]
    if not state then
        return
    end

    -- Fire callbacks
    for _, callback in pairs(parryFailCallbacks) do
        callback(characterId)
    end
end

-- Get time since last successful parry
function ParryStateMachine.getTimeSinceLastParry(characterId: string): number
    local state = characterStates[characterId]
    if not state then
        return math.huge
    end
    return os.clock() - state.lastParryTime
end

-- Get recovery progress (0-1) for cancel window checks
function ParryStateMachine.getRecoveryProgress(characterId: string): number
    local state = characterStates[characterId]
    if not state or state.state ~= 'recovery' then
        return 0
    end

    local elapsed = os.clock() - state.stateStartTime
    return math.min(1, elapsed / CombatConfig.parry.recovery)
end

-- Can dodge from current state
function ParryStateMachine.canDodgeFromParryRecovery(characterId: string): boolean
    local progress = ParryStateMachine.getRecoveryProgress(characterId)
    return progress >= MovementConfig.dodge.parryRecoveryCancelOpenPercent
end

-- Clear parry state for character
function ParryStateMachine.clearState(characterId: string)
    characterStates[characterId] = nil
end

-- Clean up on player leave
if Players then
    Players.PlayerRemoving:Connect(function(player)
        local character = player.Character
        if character then
            ParryStateMachine.clearState(character.Name)
        end
    end)
end

return ParryStateMachine
