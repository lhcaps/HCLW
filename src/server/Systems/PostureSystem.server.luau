--[[
    PostureSystem - Server authoritative posture management.
    Manages posture pool, regeneration, stagger, and guard break.
    All combat-defensive interactions go through this system.
]]

local Players = game:GetService('Players')

local CombatConfig = require(script.Parent.Parent.Parent.Shared.Config.CombatConfig)
local WeaponConfig = require(script.Parent.Parent.Parent.Shared.Config.WeaponConfig)

export type PostureState = 'normal' | 'staggered' | 'guardBroken'

export type CharacterPostureState = {
    characterId: string,
    playerId: string,
    posture: number,
    maxPosture: number,
    state: PostureState,
    stateStartTime: number,
    lastPostureDamageTime: number,
    postureRecoveryRate: number,
}

local PostureSystem = {}

-- Per-character posture states
local characterStates: { [string]: CharacterPostureState } = {}

-- Callbacks for posture events
local staggerCallbacks: { [string]: (characterId: string) -> () } = {}
local guardBreakCallbacks: { [string]: (characterId: string) -> () } = {}
local postureRecoveryCallbacks: { [string]: (characterId: string, amount: number) -> () } = {}

-- Default max posture per weapon archetype
local MAX_POSTURE_PER_ARCHETYPE: { [string]: number } = {
    sword = 100,
    axe = 120,
    hammer = 150,
    spear = 90,
    fist = 80,
    bow = 85,
}

-- Get or create posture state for character
function PostureSystem.getOrCreateState(
    characterId: string,
    playerId: string,
    weaponId: string?
): CharacterPostureState
    if characterStates[characterId] then
        return characterStates[characterId]
    end

    -- Calculate max posture from weapon
    local maxPosture = MAX_POSTURE_PER_ARCHETYPE.sword -- Default
    if weaponId then
        local weapon = WeaponConfig[weaponId]
        if weapon then
            maxPosture = MAX_POSTURE_PER_ARCHETYPE[weapon.archetype] or 100
        end
    end

    local state: CharacterPostureState = {
        characterId = characterId,
        playerId = playerId,
        posture = maxPosture,
        maxPosture = maxPosture,
        state = 'normal',
        stateStartTime = 0,
        lastPostureDamageTime = 0,
        postureRecoveryRate = 1.0,
    }

    characterStates[characterId] = state
    return state
end

-- Get current posture state
function PostureSystem.getState(characterId: string): CharacterPostureState?
    return characterStates[characterId]
end

-- Apply posture damage
function PostureSystem.applyPostureDamage(
    characterId: string,
    amount: number,
    _ignoreArmor: boolean?
): {
    actualDamage: number,
    triggeredStagger: boolean,
    triggeredGuardBreak: boolean,
}
    local state = characterStates[characterId]
    if not state then
        return { actualDamage = 0, triggeredStagger = false, triggeredGuardBreak = false }
    end

    -- Guard broken characters take extra posture damage
    if state.state == 'guardBroken' then
        amount = amount * 1.5
    end

    -- Apply damage
    local previousPosture = state.posture
    state.posture = math.max(0, state.posture - amount)
    state.lastPostureDamageTime = os.clock()

    local actualDamage = previousPosture - state.posture
    local triggeredStagger = false
    local triggeredGuardBreak = false

    -- Check for stagger (posture reaches 0)
    if state.posture <= 0 and state.state == 'normal' then
        triggeredStagger = true
        state.state = 'staggered'
        state.stateStartTime = os.clock()

        -- Fire stagger callback
        for _, callback in pairs(staggerCallbacks) do
            callback(characterId)
        end
    end

    -- Check for guard break (multiple stagger hits)
    if state.state == 'staggered' then
        local staggerDuration = CombatConfig.stagger.duration
        local elapsed = os.clock() - state.stateStartTime
        if elapsed >= staggerDuration then
            -- Re-staggered while already staggered = guard break
            triggeredGuardBreak = true
            state.state = 'guardBroken'
            state.stateStartTime = os.clock()

            -- Fire guard break callback
            for _, callback in pairs(guardBreakCallbacks) do
                callback(characterId)
            end
        end
    end

    return {
        actualDamage = actualDamage,
        triggeredStagger = triggeredStagger,
        triggeredGuardBreak = triggeredGuardBreak,
    }
end

-- Get posture percentage (0-1)
function PostureSystem.getPosturePercent(characterId: string): number
    local state = characterStates[characterId]
    if not state then
        return 1
    end
    return state.posture / state.maxPosture
end

-- Get current state
function PostureSystem.getPostureState(characterId: string): PostureState?
    local state = characterStates[characterId]
    if not state then
        return 'normal'
    end
    return state.state
end

-- Update posture (called every server tick)
function PostureSystem.update()
    local now = os.clock()

    for characterId: string, state: CharacterPostureState in pairs(characterStates) do
        if state.state == 'staggered' then
            -- Check if stagger duration has passed
            local elapsed = now - state.stateStartTime
            if elapsed >= CombatConfig.stagger.duration then
                -- Recover posture and return to normal
                local recoveryAmount = state.maxPosture * 0.5
                state.posture = math.min(state.maxPosture, state.posture + recoveryAmount)
                state.state = 'normal'
                state.postureRecoveryRate = CombatConfig.stagger.postureRecoveryMult
            end
        elseif state.state == 'guardBroken' then
            -- Guard broken - no posture regen, must wait out duration
            local elapsed = now - state.stateStartTime
            if elapsed >= CombatConfig.guardBreak.duration then
                -- Recover to 50% and return to normal
                state.posture = state.maxPosture * 0.5
                state.state = 'normal'
            end
        else
            -- Normal state - regenerate posture over time
            local timeSinceDamage = now - state.lastPostureDamageTime
            local regenDelay = CombatConfig.stamina.regenDelay

            if timeSinceDamage >= regenDelay then
                -- Start recovering posture
                local recoveryRate = state.postureRecoveryRate * 20 -- Per second
                local deltaTime = 1 / 60 -- Server tick
                local recoveryAmount = recoveryRate * deltaTime

                if recoveryAmount > 0 then
                    local previousPosture = state.posture
                    state.posture = math.min(state.maxPosture, state.posture + recoveryAmount)

                    -- Fire recovery callback
                    local actualRecovery = state.posture - previousPosture
                    if actualRecovery > 0 then
                        for _, callback in pairs(postureRecoveryCallbacks) do
                            callback(characterId, actualRecovery)
                        end
                    end
                end

                -- Gradually restore recovery rate
                state.postureRecoveryRate = math.min(1.0, state.postureRecoveryRate + 0.01)
            end
        end
    end
end

-- Refund posture (e.g., on successful parry)
function PostureSystem.refundPosture(characterId: string, amount: number)
    local state = characterStates[characterId]
    if not state then
        return
    end

    state.posture = math.min(state.maxPosture, state.posture + amount)
end

-- Apply posture penalty (e.g., on parry whiff)
function PostureSystem.applyPosturePenalty(characterId: string, amount: number)
    local state = characterStates[characterId]
    if not state then
        return
    end

    state.posture = math.max(0, state.posture - amount)
end

-- Check if character can act (not staggered or guard broken)
function PostureSystem.canAct(characterId: string): boolean
    local state = characterStates[characterId]
    if not state then
        return true
    end

    if state.state == 'staggered' then
        return CombatConfig.stagger.canAct
    end

    if state.state == 'guardBroken' then
        return CombatConfig.guardBreak.canAct
    end

    return true
end

-- Register callback for stagger
function PostureSystem.onStagger(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    staggerCallbacks[hookId] = callback
end

-- Register callback for guard break
function PostureSystem.onGuardBreak(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    guardBreakCallbacks[hookId] = callback
end

-- Register callback for posture recovery
function PostureSystem.onPostureRecovery(callback: (characterId: string, amount: number) -> ())
    local hookId = tostring(callback)
    postureRecoveryCallbacks[hookId] = callback
end

-- Clear state for character
function PostureSystem.clearState(characterId: string)
    characterStates[characterId] = nil
end

-- Clean up on player leave
Players.PlayerRemoving:Connect(function(player)
    local character = player.Character
    if character then
        PostureSystem.clearState(character.Name)
    end
end)

return PostureSystem
