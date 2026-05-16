--[[
    AttackStateMachine - Server authoritative attack timeline manager.
    Manages windup -> active -> recovery -> cooldown states.
    All timing is server-authoritative.
]]

local Players = if game then game:GetService('Players') else nil

local WeaponConfig = require(script.Parent.Parent.Parent.Shared.Config.WeaponConfig)

export type AttackState = 'idle' | 'windup' | 'active' | 'recovery' | 'cooldown'

export type CharacterAttackState = {
    characterId: string,
    playerId: string,
    weaponId: string,
    state: AttackState,
    currentAttackType: 'attack' | 'heavyAttack',
    stateStartTime: number,
    attackStartTime: number,
    comboStep: number,
    isInHitFrame: boolean,
    queuedInput: 'attack' | 'heavyAttack' | nil,
}

local AttackStateMachine = {}

-- Per-character attack states
local characterStates: { [string]: CharacterAttackState } = {}

-- Callbacks for hit frame events
local hitFrameCallbacks: { [string]: (characterId: string) -> () } = {}

local function resolveAttackType(isHeavy: boolean): 'attack' | 'heavyAttack'
    if isHeavy then
        return 'heavyAttack'
    end
    return 'attack'
end

-- Get or create attack state for character
function AttackStateMachine.getOrCreateState(
    characterId: string,
    playerId: string,
    weaponId: string
): CharacterAttackState
    if characterStates[characterId] then
        return characterStates[characterId]
    end

    local state: CharacterAttackState = {
        characterId = characterId,
        playerId = playerId,
        weaponId = weaponId,
        state = 'idle',
        currentAttackType = 'attack',
        stateStartTime = 0,
        attackStartTime = 0,
        comboStep = 1,
        isInHitFrame = false,
        queuedInput = nil,
    }

    characterStates[characterId] = state
    return state
end

-- Get current state for character
function AttackStateMachine.getState(characterId: string): CharacterAttackState?
    return characterStates[characterId]
end

-- Start an attack
function AttackStateMachine.startAttack(
    characterId: string,
    playerId: string,
    weaponId: string,
    isHeavy: boolean
): { valid: boolean, reason: string? }
    local state = AttackStateMachine.getOrCreateState(characterId, playerId, weaponId)
    local weapon = WeaponConfig[weaponId]

    if not weapon then
        return { valid = false, reason = 'invalid_weapon' }
    end

    local now = os.clock()
    local attackData = isHeavy and weapon.heavyAttack or weapon.attack

    -- Check if we can start a new attack
    if state.state == 'windup' then
        -- Can buffer during windup
        state.queuedInput = resolveAttackType(isHeavy)
        return { valid = true, reason = 'queued' }
    end

    if state.state == 'active' then
        -- Cannot cancel active frames (except specific cancel windows)
        if attackData.cooldown.canQueueNext then
            state.queuedInput = resolveAttackType(isHeavy)
        end
        return { valid = false, reason = 'in_active_frame' }
    end

    if state.state == 'recovery' then
        -- Can queue during recovery if within combo window
        local timeInState = now - state.stateStartTime
        for _, windowStart in ipairs(attackData.comboWindows) do
            if timeInState >= windowStart and timeInState < windowStart + 0.1 then
                state.queuedInput = resolveAttackType(isHeavy)
                return { valid = true, reason = 'queued' }
            end
        end
        -- Outside combo window, queue for after cooldown
        state.queuedInput = resolveAttackType(isHeavy)
        return { valid = false, reason = 'queued_after_cooldown' }
    end

    if state.state == 'cooldown' then
        -- Cannot interrupt cooldown, but can queue
        state.queuedInput = isHeavy and 'heavyAttack' or 'attack'
        return { valid = false, reason = 'queued' }
    end

    -- idle state - start new attack
    state.currentAttackType = resolveAttackType(isHeavy)
    state.attackStartTime = now
    state.stateStartTime = now
    state.state = 'windup'
    state.isInHitFrame = false
    state.comboStep = 1

    return { valid = true, reason = nil }
end

-- Update attack state (called every server tick)
function AttackStateMachine.update()
    local now = os.clock()

    for _: string, state: CharacterAttackState in pairs(characterStates) do
        local weapon = WeaponConfig[state.weaponId]
        if not weapon then
            continue
        end

        local attackData = state.currentAttackType == 'heavyAttack' and weapon.heavyAttack
            or weapon.attack

        if state.state == 'windup' then
            local elapsed = now - state.stateStartTime
            if elapsed >= attackData.windup.duration then
                -- Transition to active
                state.state = 'active'
                state.stateStartTime = now
                state.isInHitFrame = true
            end
        elseif state.state == 'active' then
            local elapsed = now - state.stateStartTime

            -- Check if we're in the hit frame window
            state.isInHitFrame = elapsed >= attackData.active.hitFrameStart
                and elapsed <= attackData.active.hitFrameEnd

            if elapsed >= attackData.active.duration then
                -- Transition to recovery
                state.state = 'recovery'
                state.stateStartTime = now
                state.isInHitFrame = false
            end
        elseif state.state == 'recovery' then
            local elapsed = now - state.stateStartTime

            -- Check for combo transition
            if state.queuedInput then
                for _, windowStart in ipairs(attackData.comboWindows) do
                    if elapsed >= windowStart and elapsed < windowStart + 0.1 then
                        -- Execute queued input
                        state.currentAttackType =
                            resolveAttackType(state.queuedInput == 'heavyAttack')
                        state.attackStartTime = now
                        state.stateStartTime = now
                        state.state = 'windup'
                        state.isInHitFrame = false
                        state.comboStep += 1
                        state.queuedInput = nil
                        break
                    end
                end
            end

            if elapsed >= attackData.recovery.duration then
                -- Transition to cooldown
                state.state = 'cooldown'
                state.stateStartTime = now
            end
        elseif state.state == 'cooldown' then
            local elapsed = now - state.stateStartTime

            -- Execute queued input after cooldown
            if state.queuedInput and elapsed >= attackData.cooldown.duration then
                state.currentAttackType = resolveAttackType(state.queuedInput == 'heavyAttack')
                state.attackStartTime = now
                state.stateStartTime = now
                state.state = 'windup'
                state.isInHitFrame = false
                state.comboStep = 1
                state.queuedInput = nil
            end
        elseif state.state == 'idle' then
            -- Execute queued input if available
            if state.queuedInput then
                state.currentAttackType = resolveAttackType(state.queuedInput == 'heavyAttack')
                state.attackStartTime = now
                state.stateStartTime = now
                state.state = 'windup'
                state.isInHitFrame = false
                state.comboStep = 1
                state.queuedInput = nil
            end
        end
    end
end

-- Check if character is in hit frame (for hit detection)
function AttackStateMachine.isInHitFrame(characterId: string): boolean
    local state = characterStates[characterId]
    if not state then
        return false
    end
    return state.isInHitFrame
end

-- Get current state info for debugging
function AttackStateMachine.getDebugInfo(characterId: string): {
    state: AttackState,
    phaseTime: number,
    isInHitFrame: boolean,
    comboStep: number,
    queued: string?,
}?
    local state = characterStates[characterId]
    if not state then
        return nil
    end

    return {
        state = state.state,
        phaseTime = os.clock() - state.stateStartTime,
        isInHitFrame = state.isInHitFrame,
        comboStep = state.comboStep,
        queued = state.queuedInput,
    }
end

-- Register callback for hit frame start
function AttackStateMachine.onHitFrameStart(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    hitFrameCallbacks[hookId] = callback
end

-- Clear attack state for character
function AttackStateMachine.clearState(characterId: string)
    characterStates[characterId] = nil
end

-- Clean up on player leave
if Players then
    Players.PlayerRemoving:Connect(function(player)
        local character = player.Character
        if character then
            AttackStateMachine.clearState(character.Name)
        end
    end)
end

return AttackStateMachine
