--[[
    CombatService - Server authoritative combat system.
    Integrates: AttackStateMachine, ParryStateMachine, PostureSystem, DodgeStateMachine, StaminaSystem.
    Server validates all combat outcomes.
]]

local Players = game:GetService('Players')
local RunService = game:GetService('RunService')

local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)
local CombatTypes = require(script.Parent.Parent.Parent.Shared.Types.CombatTypes)
local CombatConfig = require(script.Parent.Parent.Parent.Shared.Config.CombatConfig)
local WeaponConfig = require(script.Parent.Parent.Parent.Shared.Config.WeaponConfig)
local MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)

local AttackStateMachine = require(script.Parent.Parent.Systems.AttackStateMachine)
local ParryStateMachine = require(script.Parent.Parent.Systems.ParryStateMachine)
local PostureSystem = require(script.Parent.Parent.Systems.PostureSystem)
local DodgeStateMachine = require(script.Parent.Parent.Systems.DodgeStateMachine)
local StaminaSystem = require(script.Parent.Parent.Systems.StaminaSystem)

local CombatService = {}

-- Service state
local playerWeapons: { [Player]: string } = {}
local rateLimits: { [Player]: CombatTypes.RateLimitEntry } = {}
local playerBlocking: { [string]: boolean } = {}
local cancelRejectedCallbacks: { [string]: (characterId: string, reason: string) -> () } = {}

-- Server tick connection
local _updateConnection: RBXScriptConnection? = nil

-- Configuration
local RATE_LIMIT_WINDOW_MS = 1000
local RATE_LIMIT_MAX_INPUTS = 10
local INPUT_TIMEOUT_MS = 2000

-- Initialize the service
function CombatService.init()
    RemoteRegistry.initialize()

    -- Set up input handler
    local combatInputRemote = RemoteRegistry.getRemoteEvent('COMBAT_INPUT')
    combatInputRemote.OnServerEvent:Connect(function(player, payload)
        CombatService.onCombatInput(player, payload)
    end)

    -- Register dodge cancel rejected callback for logging
    DodgeStateMachine.onCancelRejected(function(characterId, reason)
        print(string.format('[CombatService] Cancel rejected: %s', reason))
    end)

    -- Start server tick for all state machines
    CombatService.startServerTick()

    print('[CombatService] Initialized with all combat systems')
end

-- Server tick (60fps)
function CombatService.startServerTick()
    AttackStateMachine.update()
    ParryStateMachine.update()
    PostureSystem.update()
    DodgeStateMachine.update()
    StaminaSystem.update()

    _updateConnection = RunService.Heartbeat:Connect(function()
        AttackStateMachine.update()
        ParryStateMachine.update()
        PostureSystem.update()
        DodgeStateMachine.update()
        StaminaSystem.update()
    end)
end

-- Process combat input from client
function CombatService.onCombatInput(player: Player, payload: any)
    if type(payload) ~= 'table' then
        CombatService.rejectInput(player, 0, 0, 'invalid_payload')
        return
    end

    local input: CombatTypes.CombatInput = {
        playerId = payload.playerId,
        sequenceNumber = payload.sequenceNumber,
        clientTimestamp = payload.clientTimestamp,
        inputType = payload.inputType,
        attackIndex = payload.attackIndex,
        comboStep = payload.comboStep,
        parryDirection = payload.parryDirection,
        dodgeDirection = payload.dodgeDirection,
        targetId = payload.targetId,
    }

    -- Validate
    local validation = CombatService.validateInput(player, input)
    if not validation.valid then
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            validation.reason
        )
        return
    end

    -- Route to appropriate handler
    if input.inputType == 'attack' or input.inputType == 'heavy_attack' then
        CombatService.processAttackInput(player, input)
    elseif input.inputType == 'parry' then
        CombatService.processParryInput(player, input)
    elseif input.inputType == 'dodge' then
        CombatService.processDodgeInput(player, input)
    elseif input.inputType == 'dodge_cancel' then
        CombatService.processCancelDodgeInput(player, input)
    elseif input.inputType == 'block' then
        CombatService.processBlockInput(player, input)
    end
end

-- Validate input
function CombatService.validateInput(
    player: Player,
    input: CombatTypes.CombatInput
): CombatTypes.InputValidationResult
    if not player or not player:IsA('Player') then
        return { valid = false, reason = 'invalid_player' }
    end

    local character = player.Character
    if not character then
        return { valid = false, reason = 'no_character' }
    end

    local characterId = character.Name

    -- Check if can act (not staggered or guard broken)
    if not PostureSystem.canAct(characterId) then
        return { valid = false, reason = 'cannot_act' }
    end

    -- Check sequence
    if type(input.sequenceNumber) ~= 'number' then
        return { valid = false, reason = 'missing_sequence' }
    end

    -- Check timestamp
    local now = os.clock() * 1000
    if now - input.clientTimestamp > INPUT_TIMEOUT_MS then
        return { valid = false, reason = 'input_timeout' }
    end

    -- Check input type
    local validTypes: { [string]: boolean } = {
        attack = true,
        parry = true,
        dodge = true,
        heavy_attack = true,
        block = true,
    }
    if not validTypes[input.inputType] then
        return { valid = false, reason = 'invalid_input_type' }
    end

    -- Rate limit
    if not CombatService.checkRateLimit(player) then
        return { valid = false, reason = 'rate_limited' }
    end

    return { valid = true }
end

-- Rate limit check
function CombatService.checkRateLimit(player: Player): boolean
    local now = os.clock() * 1000
    local entry = rateLimits[player]

    if not entry then
        rateLimits[player] = {
            lastInputTime = now,
            inputCount = 1,
            firstInputTime = now,
        }
        return true
    end

    if now - entry.firstInputTime > RATE_LIMIT_WINDOW_MS then
        rateLimits[player] = {
            lastInputTime = now,
            inputCount = 1,
            firstInputTime = now,
        }
        return true
    end

    entry.inputCount += 1
    entry.lastInputTime = now

    return entry.inputCount <= RATE_LIMIT_MAX_INPUTS
end

-- Process attack input
function CombatService.processAttackInput(player: Player, input: CombatTypes.CombatInput)
    local character = player.Character
    if not character then
        return
    end

    local characterId = character.Name
    local playerId = tostring(player.UserId)
    local weaponId = playerWeapons[player] or 'sword_basic'
    local isHeavy = input.inputType == 'heavy_attack'

    -- Check if character is in a state where they can attack
    local parryState = ParryStateMachine.getState(characterId)
    local dodgeState = DodgeStateMachine.getState(characterId)

    -- Cannot attack during parry active window
    if parryState and parryState.state == 'active' then
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            'parry_active'
        )
        return
    end

    -- Cannot attack during dodge travel/recovery
    if dodgeState and (dodgeState.state == 'travel' or dodgeState.state == 'recovery') then
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            'dodge_active'
        )
        return
    end

    -- Start attack
    local result = AttackStateMachine.startAttack(characterId, playerId, weaponId, isHeavy)
    local now = os.clock() * 1000

    if result.valid then
        local response: CombatTypes.CombatInputResult = {
            sequenceNumber = input.sequenceNumber,
            clientTimestamp = input.clientTimestamp,
            serverTimestamp = now,
            accepted = true,
            rejectedReason = nil,
            outcome = 'none',
            effects = {},
        }
        CombatService.sendResult(player, response)
        print(string.format('[CombatService] Attack: %s, weapon=%s', input.inputType, weaponId))
    else
        local response: CombatTypes.CombatInputResult = {
            sequenceNumber = input.sequenceNumber,
            clientTimestamp = input.clientTimestamp,
            serverTimestamp = now,
            accepted = true,
            rejectedReason = result.reason,
            outcome = 'none',
            effects = {},
        }
        CombatService.sendResult(player, response)
    end
end

-- Process parry input
function CombatService.processParryInput(player: Player, input: CombatTypes.CombatInput)
    local character = player.Character
    if not character then
        return
    end

    local characterId = character.Name
    local playerId = tostring(player.UserId)
    local direction = input.parryDirection or 'high'

    -- Check stamina
    if not StaminaSystem.hasEnoughStamina(characterId, CombatConfig.stamina.parryCost) then
        CombatService.rejectInput(player, input.sequenceNumber, input.clientTimestamp, 'no_stamina')
        return
    end

    -- Check if can parry from current state
    local dodgeState = DodgeStateMachine.getState(characterId)
    if dodgeState and dodgeState.state ~= 'idle' then
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            'cannot_parry_during_dodge'
        )
        return
    end

    -- Start parry
    local result = ParryStateMachine.startParry(characterId, playerId, direction)

    if result.valid then
        -- Consume stamina
        StaminaSystem.consumeStamina(characterId, CombatConfig.stamina.parryCost)

        local now = os.clock() * 1000
        local response: CombatTypes.CombatInputResult = {
            sequenceNumber = input.sequenceNumber,
            clientTimestamp = input.clientTimestamp,
            serverTimestamp = now,
            accepted = true,
            rejectedReason = nil,
            outcome = 'none',
            effects = {},
        }
        CombatService.sendResult(player, response)
        print(string.format('[CombatService] Parry: %s', direction))
    else
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            result.reason
        )
    end
end

-- Process dodge input
function CombatService.processDodgeInput(player: Player, input: CombatTypes.CombatInput)
    local character = player.Character
    if not character then
        return
    end

    local characterId = character.Name
    local playerId = tostring(player.UserId)

    -- Determine dodge type based on weapon
    local weaponId = playerWeapons[player] or 'sword_basic'
    local weapon = WeaponConfig[weaponId]
    local dodgeType: 'light' | 'heavy' = 'light'

    if weapon then
        -- Heavy weapons: hammer, greatsword, axe
        if
            weapon.archetype == 'hammer'
            or weapon.id == 'sword_heavy'
            or weapon.archetype == 'axe'
        then
            dodgeType = 'heavy'
        end
    end

    -- Check stamina
    local staminaCost = DodgeStateMachine.getStaminaCost(dodgeType)
    if not StaminaSystem.hasEnoughStamina(characterId, staminaCost) then
        CombatService.rejectInput(player, input.sequenceNumber, input.clientTimestamp, 'no_stamina')
        return
    end

    -- Check if can dodge from current state
    -- Cannot dodge during parry active window
    local parryState = ParryStateMachine.getState(characterId)
    if parryState and parryState.state == 'active' then
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            'parry_active'
        )
        return
    end

    -- Cannot dodge during attack active frame
    local attackState = AttackStateMachine.getState(characterId)
    if attackState and attackState.isInHitFrame then
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            'in_active_frame'
        )
        return
    end

    -- Start dodge
    local direction = Vector3.new(0, 0, -1) -- Default backward
    local result = DodgeStateMachine.startDodge(characterId, playerId, dodgeType, direction)

    if result.valid then
        -- Consume stamina
        StaminaSystem.consumeStamina(characterId, staminaCost)
        DodgeStateMachine.fireDodgeStart(characterId, dodgeType)

        local now = os.clock() * 1000
        local response: CombatTypes.CombatInputResult = {
            sequenceNumber = input.sequenceNumber,
            clientTimestamp = input.clientTimestamp,
            serverTimestamp = now,
            accepted = true,
            rejectedReason = nil,
            outcome = 'none',
            effects = {},
        }
        CombatService.sendResult(player, response)
        print(string.format('[CombatService] Dodge: %s', dodgeType))
    else
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            result.reason
        )
    end
end

-- Process block input (shell)
function CombatService.processBlockInput(player: Player, input: CombatTypes.CombatInput)
    local character = player.Character
    if not character then
        return
    end

    local characterId = character.Name
    playerBlocking[characterId] = true

    local now = os.clock() * 1000
    local response: CombatTypes.CombatInputResult = {
        sequenceNumber = input.sequenceNumber,
        clientTimestamp = input.clientTimestamp,
        serverTimestamp = now,
        accepted = true,
        rejectedReason = nil,
        outcome = 'none',
        effects = {},
    }
    CombatService.sendResult(player, response)
end

-- Process cancel dodge input (dodge from attack/parry/block recovery)
function CombatService.processCancelDodgeInput(player: Player, input: CombatTypes.CombatInput)
    local character = player.Character
    if not character then
        return
    end

    local characterId = character.Name
    local playerId = tostring(player.UserId)
    local weaponId = playerWeapons[player] or 'sword_basic'
    local source = input.cancelSource or 'attack'

    -- Determine dodge type
    local weapon = WeaponConfig[weaponId]
    local dodgeType: 'light' | 'heavy' = 'light'
    if weapon then
        if
            weapon.archetype == 'hammer'
            or weapon.id == 'sword_heavy'
            or weapon.archetype == 'axe'
        then
            dodgeType = 'heavy'
        end
    end

    -- Check attack recovery window for cancel (for attack source)
    if source == 'attack' then
        local attackState = AttackStateMachine.getState(characterId)
        if not attackState or attackState.state ~= 'recovery' then
            CombatService.rejectInput(
                player,
                input.sequenceNumber,
                input.clientTimestamp,
                'cancel_no_attack_to_cancel'
            )
            return
        end

        local progress = DodgeStateMachine.getAttackRecoveryProgress(characterId, weaponId)
        local cancelWeapon = WeaponConfig[weaponId]
        if cancelWeapon and cancelWeapon.dodgeCancel then
            if progress < cancelWeapon.dodgeCancel.minRecoveryProgress then
                CombatService.rejectInput(
                    player,
                    input.sequenceNumber,
                    input.clientTimestamp,
                    'cancel_recovery_not_open'
                )
                return
            end
        end
    end

    -- Check parry recovery window for cancel (for parry source)
    if source == 'parry' then
        local parryState = ParryStateMachine.getState(characterId)
        if not parryState or parryState.state ~= 'recovery' then
            CombatService.rejectInput(
                player,
                input.sequenceNumber,
                input.clientTimestamp,
                'cancel_no_parry_to_cancel'
            )
            return
        end

        local progress = ParryStateMachine.getRecoveryProgress(characterId)
        if progress < MovementConfig.dodge.parryRecoveryCancelOpenPercent then
            CombatService.rejectInput(
                player,
                input.sequenceNumber,
                input.clientTimestamp,
                'cancel_recovery_not_open'
            )
            return
        end
    end

    -- Block list check via DodgeStateMachine
    local canCancel = DodgeStateMachine.canCancelFromState(characterId, source, weaponId)
    if not canCancel.valid then
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            canCancel.reason
        )
        return
    end

    -- Check stamina
    local cost = DodgeStateMachine.getCancelStaminaCost(source, dodgeType, weaponId)
    if not StaminaSystem.hasEnoughStamina(characterId, cost) then
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            'cancel_insufficient_stamina'
        )
        return
    end

    -- Get direction
    local direction = Vector3.new(0, 0, -1) -- Default backward
    if input.dodgeDirection then
        local cam = workspace.CurrentCamera
        if cam then
            local dirMap = {
                forward = Vector3.new(0, 0, -1),
                backward = Vector3.new(0, 0, 1),
                left = Vector3.new(-1, 0, 0),
                right = Vector3.new(1, 0, 0),
            }
            direction = dirMap[input.dodgeDirection] or Vector3.new(0, 0, -1)
        end
    end

    -- Start cancel dodge
    local result = DodgeStateMachine.startCancelDodge(
        characterId,
        playerId,
        dodgeType,
        direction,
        source,
        weaponId
    )

    if result.valid then
        StaminaSystem.consumeStamina(characterId, cost)

        local now = os.clock() * 1000
        local response: CombatTypes.CombatInputResult = {
            sequenceNumber = input.sequenceNumber,
            clientTimestamp = input.clientTimestamp,
            serverTimestamp = now,
            accepted = true,
            rejectedReason = nil,
            outcome = 'cancel_dodged',
            effects = {},
        }
        CombatService.sendResult(player, response)
        print(string.format('[CombatService] Cancel Dodge: %s from %s', dodgeType, source))
    else
        CombatService.rejectInput(
            player,
            input.sequenceNumber,
            input.clientTimestamp,
            result.reason
        )

        -- Fire cancel rejected callback for local feedback
        for _, callback in pairs(cancelRejectedCallbacks) do
            callback(characterId, result.reason)
        end
    end
end

-- Send result to client
function CombatService.sendResult(player: Player, result: CombatTypes.CombatInputResult)
    local resultRemote = RemoteRegistry.getRemoteEvent('COMBAT_RESULT')
    resultRemote:FireClient(player, result)
end

-- Reject input
function CombatService.rejectInput(
    player: Player,
    sequenceNumber: number,
    clientTimestamp: number,
    reason: string
)
    local now = os.clock() * 1000
    local result: CombatTypes.CombatInputResult = {
        sequenceNumber = sequenceNumber,
        clientTimestamp = clientTimestamp,
        serverTimestamp = now,
        accepted = false,
        rejectedReason = reason,
        outcome = 'none',
        effects = {},
    }
    CombatService.sendResult(player, result)
end

-- Set player's weapon
function CombatService.setPlayerWeapon(player: Player, weaponId: string)
    if WeaponConfig[weaponId] then
        playerWeapons[player] = weaponId
        print(string.format('[CombatService] Weapon: %s', weaponId))
    end
end

-- Get debug info for player
function CombatService.getDebugInfo(player: Player): { [string]: any }?
    local character = player.Character
    if not character then
        return nil
    end

    local characterId = character.Name

    return {
        attack = AttackStateMachine.getDebugInfo(characterId),
        parry = ParryStateMachine.getState(characterId),
        dodge = DodgeStateMachine.getDebugInfo(characterId),
        posture = PostureSystem.getState(characterId),
        stamina = StaminaSystem.getStamina(characterId),
        blocking = playerBlocking[characterId] or false,
    }
end

-- Clean up
Players.PlayerRemoving:Connect(function(player)
    local character = player.Character
    if character then
        local characterId = character.Name
        AttackStateMachine.clearState(characterId)
        ParryStateMachine.clearState(characterId)
        PostureSystem.clearState(characterId)
        DodgeStateMachine.clearState(characterId)
        StaminaSystem.clearState(characterId)
        playerBlocking[characterId] = nil
    end
    playerWeapons[player] = nil
    rateLimits[player] = nil
end)

return CombatService
