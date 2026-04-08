--[[
    DodgeStateMachine - Server authoritative dodge system (shell).
    Manages dodge states: idle -> startup -> iframe -> travel -> recovery -> cooldown -> idle.
    Shell implementation: states work, but dodge cancel logic is not fully implemented yet.
]]

local Players = game:GetService('Players')

local MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)
local CombatConfig = require(script.Parent.Parent.Parent.Shared.Config.CombatConfig)
local WeaponConfig = require(script.Parent.Parent.Parent.Shared.Config.WeaponConfig)
local AttackStateMachine = require(script.Parent.Parent.AttackStateMachine)
local PostureSystem = require(script.Parent.Parent.PostureSystem)

export type DodgeState = 'idle' | 'startup' | 'iframe' | 'travel' | 'recovery' | 'cooldown'

export type DodgeType = 'light' | 'heavy'

export type CharacterDodgeState = {
    characterId: string,
    playerId: string,
    state: DodgeState,
    stateStartTime: number,
    dodgeType: DodgeType,
    direction: Vector3,
    isInIFrame: boolean,
    cooldownEndTime: number,
    staminaSpent: number,
}

local DodgeStateMachine = {}

-- Per-character dodge states
local characterStates: { [string]: CharacterDodgeState } = {}

-- Callbacks for dodge events
local dodgeStartCallbacks: { [string]: (characterId: string, dodgeType: DodgeType) -> () } = {}
local cancelStartCallbacks: { [string]: (characterId: string, dodgeType: DodgeType, fromState: string) -> () } =
    {}
local cancelRejectedCallbacks: { [string]: (characterId: string, reason: string) -> () } = {}
local iFrameStartCallbacks: { [string]: (characterId: string) -> () } = {}
local iFrameEndCallbacks: { [string]: (characterId: string) -> () } = {}

-- Get or create dodge state for character
function DodgeStateMachine.getOrCreateState(
    characterId: string,
    playerId: string
): CharacterDodgeState
    if characterStates[characterId] then
        return characterStates[characterId]
    end

    local state: CharacterDodgeState = {
        characterId = characterId,
        playerId = playerId,
        state = 'idle',
        stateStartTime = 0,
        dodgeType = 'light',
        direction = Vector3.new(0, 0, -1),
        isInIFrame = false,
        cooldownEndTime = 0,
        staminaSpent = 0,
    }

    characterStates[characterId] = state
    return state
end

-- Get current dodge state
function DodgeStateMachine.getState(characterId: string): CharacterDodgeState?
    return characterStates[characterId]
end

-- Start dodge
function DodgeStateMachine.startDodge(
    characterId: string,
    playerId: string,
    dodgeType: DodgeType,
    direction: Vector3
): { valid: boolean, reason: string? }
    local state = DodgeStateMachine.getOrCreateState(characterId, playerId)
    local now = os.clock()

    -- Check if can start dodge
    if state.state ~= 'idle' then
        return { valid = false, reason = 'not_idle' }
    end

    -- Check cooldown
    if now < state.cooldownEndTime then
        return { valid = false, reason = 'on_cooldown' }
    end

    -- Start dodge
    state.state = 'startup'
    state.stateStartTime = now
    state.dodgeType = dodgeType
    state.direction = direction
    state.isInIFrame = false

    -- Calculate stamina cost
    local staminaCost = if dodgeType == 'light'
        then MovementConfig.dodge.staminaCost
        else MovementConfig.dodge.staminaCostHeavy
    state.staminaSpent = staminaCost

    return { valid = true, reason = nil }
end

-- Check if character can start dodge
function DodgeStateMachine.canStartDodge(characterId: string): boolean
    local state = characterStates[characterId]
    if not state then
        return true
    end

    if state.state ~= 'idle' then
        return false
    end

    local now = os.clock()
    return now >= state.cooldownEndTime
end

-- Get stamina cost for dodge type
function DodgeStateMachine.getStaminaCost(dodgeType: DodgeType): number
    if dodgeType == 'light' then
        return MovementConfig.dodge.staminaCost
    else
        return MovementConfig.dodge.staminaCostHeavy
    end
end

-- Check if dodge cancel is allowed from a given source state
-- Returns { valid, reason } — reason is only set when valid == false
function DodgeStateMachine.canCancelFromState(
    characterId: string,
    source: 'attack' | 'parry' | 'block',
    weaponId: string
): { valid: boolean, reason: string? }
    local state = characterStates[characterId]
    if not state then
        return { valid = false, reason = 'no_state' }
    end

    -- MUST be in a cancel-eligible state: dodge idle (for initiating cancel from parry/block)
    -- OR already mid-dodge (for recovery cancel, which uses the recovery window)
    -- Block list from CombatConfig
    if CombatConfig.dodgeCancel.blocks.attackActive then
        -- Check if character is in attack active frame
        local attackState = AttackStateMachine.getState(characterId)
        if attackState and attackState.state == 'active' then
            return { valid = false, reason = 'cancel_blocked_attack_active' }
        end
    end

    if CombatConfig.dodgeCancel.blocks.guardBroken then
        -- Check if character is guard broken
        local postureState = PostureSystem.getState(characterId)
        if postureState and postureState.state == 'guardBroken' then
            return { valid = false, reason = 'cancel_blocked_guard_break' }
        end
    end

    if CombatConfig.dodgeCancel.blocks.hardStunned then
        -- Check if character is hard stunned (staggered)
        local postureState = PostureSystem.getState(characterId)
        if postureState and postureState.state == 'staggered' then
            return { valid = false, reason = 'cancel_blocked_hard_stun' }
        end
    end

    -- Cannot cancel from own dodge recovery/cooldown
    if state.state == 'recovery' and CombatConfig.dodgeCancel.blocks.dodgeRecovery then
        return { valid = false, reason = 'cancel_blocked_dodge_recovery' }
    end

    if state.state == 'cooldown' and CombatConfig.dodgeCancel.blocks.dodgeCooldown then
        return { valid = false, reason = 'cancel_blocked_dodge_cooldown' }
    end

    -- Must be idle to initiate a cancel (for parry/block sources)
    if state.state ~= 'idle' then
        return { valid = false, reason = 'not_idle' }
    end

    -- Check cooldown gate
    local now = os.clock()
    local cooldownRemaining = state.cooldownEndTime - now
    if
        cooldownRemaining > 0
        and cooldownRemaining > CombatConfig.dodgeCancel.minCooldownRemaining
    then
        return { valid = false, reason = 'on_cooldown' }
    end

    -- Check weapon archetype allows cancel
    local weapon = WeaponConfig[weaponId]
    if weapon and weapon.dodgeCancel and not weapon.dodgeCancel.allowsCancel then
        return { valid = false, reason = 'cancel_weapon_forbids' }
    end

    return { valid = true, reason = nil }
end

-- Get cancel stamina cost for a given source and weapon
function DodgeStateMachine.getCancelStaminaCost(
    source: 'attack' | 'parry' | 'block',
    dodgeType: DodgeType,
    weaponId: string
): number
    local baseCost = if dodgeType == 'light'
        then MovementConfig.dodge.staminaCost
        else MovementConfig.dodge.staminaCostHeavy

    local extraCost = 0

    if source == 'attack' then
        local weapon = WeaponConfig[weaponId]
        if weapon and weapon.dodgeCancel then
            extraCost = weapon.dodgeCancel.extraStaminaCost
        end
    elseif source == 'parry' then
        extraCost = CombatConfig.dodgeCancel.parryRecoveryCancelStamina
    elseif source == 'block' then
        extraCost = CombatConfig.dodgeCancel.blockReleaseCancelStamina
    end

    return baseCost + extraCost
end

-- Start a cancel dodge (dodge initiated from combat recovery state)
-- source: which combat state we are canceling from
function DodgeStateMachine.startCancelDodge(
    characterId: string,
    playerId: string,
    dodgeType: DodgeType,
    direction: Vector3,
    source: 'attack' | 'parry' | 'block',
    weaponId: string
): { valid: boolean, reason: string? }
    local state = characterStates[characterId]

    -- Validate cancel eligibility
    local canCancel = DodgeStateMachine.canCancelFromState(characterId, source, weaponId)
    if not canCancel.valid then
        return canCancel
    end

    -- Check stamina
    local cost = DodgeStateMachine.getCancelStaminaCost(source, dodgeType, weaponId)
    if cost <= 0 then
        return { valid = false, reason = 'cancel_insufficient_stamina' }
    end

    -- Check cooldown gate
    local now = os.clock()
    if state and state.cooldownEndTime > now then
        local remaining = state.cooldownEndTime - now
        if remaining > CombatConfig.dodgeCancel.minCooldownRemaining then
            return { valid = false, reason = 'on_cooldown' }
        end
    end

    -- Start dodge
    local newState: CharacterDodgeState = {
        characterId = characterId,
        playerId = playerId,
        state = 'startup',
        stateStartTime = now,
        dodgeType = dodgeType,
        direction = direction,
        isInIFrame = false,
        cooldownEndTime = 0,
        staminaSpent = cost,
    }

    -- Apply cooldown penalty from weapon archetype
    local weapon = WeaponConfig[weaponId]
    if weapon and weapon.dodgeCancel then
        newState.cooldownEndTime = now
            + MovementConfig.dodge.cooldown
            + weapon.dodgeCancel.cooldownPenalty
    else
        newState.cooldownEndTime = now + MovementConfig.dodge.cooldown
    end

    characterStates[characterId] = newState

    -- Fire cancel start callback
    for _, callback in pairs(cancelStartCallbacks) do
        callback(characterId, dodgeType, source)
    end

    return { valid = true, reason = nil }
end

-- Update dodge state (called every server tick)
function DodgeStateMachine.update()
    local now = os.clock()

    for characterId: string, state: CharacterDodgeState in pairs(characterStates) do
        local elapsed = now - state.stateStartTime

        if state.state == 'startup' then
            if elapsed >= MovementConfig.dodge.startup then
                -- Transition to iframe
                state.state = 'iframe'
                state.stateStartTime = now
                state.isInIFrame = true

                -- Fire iframe start callback
                for _, callback in pairs(iFrameStartCallbacks) do
                    callback(characterId)
                end
            end
        elseif state.state == 'iframe' then
            if elapsed >= MovementConfig.dodge.iFrameWindow then
                -- Transition to travel
                state.state = 'travel'
                state.stateStartTime = now
                state.isInIFrame = false

                -- Fire iframe end callback
                for _, callback in pairs(iFrameEndCallbacks) do
                    callback(characterId)
                end
            end
        elseif state.state == 'travel' then
            if elapsed >= MovementConfig.dodge.travel then
                -- Transition to recovery
                state.state = 'recovery'
                state.stateStartTime = now
            end
        elseif state.state == 'recovery' then
            if elapsed >= MovementConfig.dodge.recovery then
                -- Transition to cooldown
                state.state = 'cooldown'
                state.stateStartTime = now
                state.cooldownEndTime = now + MovementConfig.dodge.cooldown
            end
        elseif state.state == 'cooldown' then
            if elapsed >= MovementConfig.dodge.cooldown then
                -- Back to idle
                state.state = 'idle'
            end
        end
    end
end

-- Check if character is in i-frame
function DodgeStateMachine.isInIFrame(characterId: string): boolean
    local state = characterStates[characterId]
    if not state then
        return false
    end
    return state.isInIFrame
end

-- Check if character can be hit (for hit detection)
function DodgeStateMachine.canBeHit(characterId: string): boolean
    local state = characterStates[characterId]
    if not state then
        return true
    end

    -- Cannot be hit during iframe
    return not state.isInIFrame
end

-- Get recovery cancel window progress (0-1)
function DodgeStateMachine.getRecoveryProgress(characterId: string): number
    local state = characterStates[characterId]
    if not state or state.state ~= 'recovery' then
        return 0
    end

    local elapsed = os.clock() - state.stateStartTime
    return math.min(1, elapsed / MovementConfig.dodge.recovery)
end

-- Get attack recovery cancel window progress (0-1) for weapon-specific cancel
function DodgeStateMachine.getAttackRecoveryProgress(characterId: string, weaponId: string): number
    local attackState = AttackStateMachine.getState(characterId)
    if not attackState or attackState.state ~= 'recovery' then
        return 0
    end

    local weapon = WeaponConfig[weaponId]
    if not weapon then
        return 0
    end

    local attackData = attackState.currentAttackType == 'heavyAttack' and weapon.heavyAttack
        or weapon.attack
    local elapsed = os.clock() - attackState.stateStartTime
    local recoveryDuration = attackData.recovery.duration
    local cancelOpenAt = attackData.recovery.cancelOpenAt

    if elapsed < cancelOpenAt then
        return 0
    end

    return math.min(1, (elapsed - cancelOpenAt) / (recoveryDuration - cancelOpenAt))
end

-- Can dodge cancel from current recovery state (shell - not fully implemented)
function DodgeStateMachine.canDodgeCancelFromRecovery(characterId: string): boolean
    local progress = DodgeStateMachine.getRecoveryProgress(characterId)
    return progress >= MovementConfig.dodge.recoveryCancelOpenPercent
end

-- Register callback for dodge start
function DodgeStateMachine.onDodgeStart(callback: (characterId: string, dodgeType: DodgeType) -> ())
    local hookId = tostring(callback)
    dodgeStartCallbacks[hookId] = callback
end

-- Register callback for i-frame start
function DodgeStateMachine.onIFrameStart(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    iFrameStartCallbacks[hookId] = callback
end

-- Register callback for i-frame end
function DodgeStateMachine.onIFrameEnd(callback: (characterId: string) -> ())
    local hookId = tostring(callback)
    iFrameEndCallbacks[hookId] = callback
end

-- Register callback for cancel dodge start
function DodgeStateMachine.onCancelStart(callback: (
    characterId: string,
    dodgeType: DodgeType,
    fromState: string
) -> ())
    local hookId = tostring(callback)
    cancelStartCallbacks[hookId] = callback
end

-- Register callback for cancel rejected
function DodgeStateMachine.onCancelRejected(callback: (characterId: string, reason: string) -> ())
    local hookId = tostring(callback)
    cancelRejectedCallbacks[hookId] = callback
end

-- Fire dodge start callback
function DodgeStateMachine.fireDodgeStart(characterId: string, dodgeType: DodgeType)
    for _, callback in pairs(dodgeStartCallbacks) do
        callback(characterId, dodgeType)
    end
end

-- Get current dodge direction
function DodgeStateMachine.getDirection(characterId: string): Vector3?
    local state = characterStates[characterId]
    if not state then
        return nil
    end
    return state.direction
end

-- Get debug info
function DodgeStateMachine.getDebugInfo(characterId: string): {
    state: DodgeState,
    isInIFrame: boolean,
    cooldownRemaining: number,
}?
    local state = characterStates[characterId]
    if not state then
        return nil
    end

    local now = os.clock()
    local cooldownRemaining = math.max(0, state.cooldownEndTime - now)

    return {
        state = state.state,
        isInIFrame = state.isInIFrame,
        cooldownRemaining = cooldownRemaining,
    }
end

-- Clear state for character
function DodgeStateMachine.clearState(characterId: string)
    characterStates[characterId] = nil
end

-- Clean up on player leave
Players.PlayerRemoving:Connect(function(player)
    local character = player.Character
    if character then
        DodgeStateMachine.clearState(character.Name)
    end
end)

return DodgeStateMachine
