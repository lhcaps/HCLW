--[[
    CombatController - Client-side combat input handler.
    Sends typed combat inputs to server via RemoteRegistry.
    Handles sequence numbers, timestamps, and animation markers.
]]

local Players = game:GetService('Players')
local UserInputService = game:GetService('UserInputService')
local RunService = game:GetService('RunService')

local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)
local CombatTypes = require(script.Parent.Parent.Parent.Shared.Types.CombatTypes)
local WeaponConfig = require(script.Parent.Parent.Parent.Shared.Config.WeaponConfig)

local CombatController = {}

-- Local state
local localPlayer = Players.LocalPlayer
local nextSequenceNumber = 1
local pendingInputs: { [number]: CombatTypes.CombatInput } = {}

-- Client-side attack timeline state (for animation sync)
local attackTimeline: {
    isAttacking: boolean,
    currentPhase: 'idle' | 'windup' | 'active' | 'recovery' | 'cooldown',
    phaseStartTime: number,
    currentWeaponId: string,
    currentAttackType: 'attack' | 'heavyAttack',
} =
    {
        isAttacking = false,
        currentPhase = 'idle',
        phaseStartTime = 0,
        currentWeaponId = 'sword_basic',
        currentAttackType = 'attack',
    }

-- Configuration
local COMBAT_KEYBINDINGS = {
    attack = Enum.KeyCode.F,
    parry = Enum.KeyCode.E,
    dodge = Enum.KeyCode.Space,
    heavy_attack = Enum.KeyCode.R,
}

-- Input state
local isInputEnabled = true

-- Animation marker callbacks (for hit frame hooks)
local markerCallbacks: { [string]: () -> () } = {}

function CombatController.init()
    -- Listen for results from server
    local resultRemote = RemoteRegistry.getRemoteEvent('COMBAT_RESULT')
    resultRemote.OnClientEvent:Connect(function(result: CombatTypes.CombatInputResult)
        CombatController.onCombatResult(result)
    end)

    -- Set up input listeners
    CombatController.setupInputListeners()

    -- Start client-side timeline update
    CombatController.startTimelineUpdate()

    -- Set up default weapon
    CombatController.setWeapon('sword_basic')

    print('[CombatController] Initialized')
end

-- Set up keyboard input listeners
function CombatController.setupInputListeners()
    -- Attack input
    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then
            return
        end
        if not isInputEnabled then
            return
        end

        if input.KeyCode == COMBAT_KEYBINDINGS.attack then
            CombatController.sendAttack()
        elseif input.KeyCode == COMBAT_KEYBINDINGS.parry then
            CombatController.sendParry('high')
        elseif input.KeyCode == COMBAT_KEYBINDINGS.heavy_attack then
            CombatController.sendHeavyAttack()
        end
    end)

    -- Dodge (Space with direction)
    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then
            return
        end
        if not isInputEnabled then
            return
        end

        if input.KeyCode == COMBAT_KEYBINDINGS.dodge then
            local camera = workspace.CurrentCamera
            if camera then
                local moveDir = CombatController.getMovementDirection()
                if moveDir.Magnitude > 0 then
                    CombatController.sendDodge(moveDir)
                else
                    CombatController.sendDodge('backward')
                end
            end
        end
    end)
end

-- Client-side timeline update (synced with server)
function CombatController.startTimelineUpdate()
    RunService.RenderStepped:Connect(function()
        CombatController.updateTimeline()
    end)
end

-- Update local attack timeline
function CombatController.updateTimeline()
    if not attackTimeline.isAttacking then
        return
    end

    local weapon = WeaponConfig[attackTimeline.currentWeaponId]
    if not weapon then
        return
    end

    local attackData = attackTimeline.currentAttackType == 'heavyAttack' and weapon.heavyAttack
        or weapon.attack
    local elapsed = os.clock() - attackTimeline.phaseStartTime

    -- State transitions based on elapsed time
    if attackTimeline.currentPhase == 'windup' then
        if elapsed >= attackData.windup.duration then
            attackTimeline.currentPhase = 'active'
            attackTimeline.phaseStartTime = os.clock()
            CombatController.onPhaseChange('active')
        end
    elseif attackTimeline.currentPhase == 'active' then
        if elapsed >= attackData.active.duration then
            attackTimeline.currentPhase = 'recovery'
            attackTimeline.phaseStartTime = os.clock()
            CombatController.onPhaseChange('recovery')
        end

        -- Check for hit frame
        if
            elapsed >= attackData.active.hitFrameStart
            and elapsed <= attackData.active.hitFrameEnd
        then
            CombatController.onHitFrame()
        end
    elseif attackTimeline.currentPhase == 'recovery' then
        if elapsed >= attackData.recovery.duration then
            attackTimeline.currentPhase = 'cooldown'
            attackTimeline.phaseStartTime = os.clock()
            CombatController.onPhaseChange('cooldown')
        end
    elseif attackTimeline.currentPhase == 'cooldown' then
        if elapsed >= attackData.cooldown.duration then
            attackTimeline.currentPhase = 'idle'
            attackTimeline.isAttacking = false
            CombatController.onPhaseChange('idle')
        end
    end
end

-- Called when attack phase changes
function CombatController.onPhaseChange(phase: string)
    print(string.format('[CombatController] Phase: %s', phase))

    -- Animation triggers would go here
    -- For now, just logging
end

-- Called when in hit frame (for marker hooks)
function CombatController.onHitFrame()
    -- Fire all registered hit frame callbacks
    for _, callback in pairs(markerCallbacks) do
        callback()
    end
end

-- Register a callback for hit frame events
function CombatController.onAnimationMarker(callback: () -> ())
    local hookId = tostring(callback)
    markerCallbacks[hookId] = callback
end

-- Get movement direction from camera perspective
function CombatController.getMovementDirection(): Vector3
    local moveVector = Vector3.new(0, 0, 0)

    if UserInputService:IsKeyDown(Enum.KeyCode.W) then
        moveVector.Z -= 1
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.S) then
        moveVector.Z += 1
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.A) then
        moveVector.X -= 1
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.D) then
        moveVector.X += 1
    end

    local camera = workspace.CurrentCamera
    if camera then
        local camCFrame = camera.CFrame
        moveVector = camCFrame:VectorToWorldSpace(moveVector)
        moveVector = Vector3.new(moveVector.X, 0, moveVector.Z).Unit
    end

    return moveVector
end

-- Set current weapon
function CombatController.setWeapon(weaponId: string)
    if WeaponConfig[weaponId] then
        attackTimeline.currentWeaponId = weaponId
        print(string.format('[CombatController] Weapon set: %s', weaponId))
    end
end

-- Send attack input
function CombatController.sendAttack(targetId: string?)
    local character = localPlayer.Character
    if not character then
        return
    end

    local seq = nextSequenceNumber
    nextSequenceNumber += 1

    local input: CombatTypes.CombatInput = {
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = seq,
        clientTimestamp = os.clock() * 1000,
        inputType = 'attack',
        attackIndex = 1,
        comboStep = 1,
        parryDirection = nil,
        dodgeDirection = nil,
        targetId = targetId,
    }

    pendingInputs[seq] = input
    CombatController.fireInput(input)

    -- Update local timeline
    attackTimeline.isAttacking = true
    attackTimeline.currentPhase = 'windup'
    attackTimeline.phaseStartTime = os.clock()
    attackTimeline.currentAttackType = 'attack'
end

-- Send heavy attack input
function CombatController.sendHeavyAttack(targetId: string?)
    local character = localPlayer.Character
    if not character then
        return
    end

    local seq = nextSequenceNumber
    nextSequenceNumber += 1

    local input: CombatTypes.CombatInput = {
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = seq,
        clientTimestamp = os.clock() * 1000,
        inputType = 'heavy_attack',
        attackIndex = 1,
        comboStep = 1,
        parryDirection = nil,
        dodgeDirection = nil,
        targetId = targetId,
    }

    pendingInputs[seq] = input
    CombatController.fireInput(input)

    -- Update local timeline
    attackTimeline.isAttacking = true
    attackTimeline.currentPhase = 'windup'
    attackTimeline.phaseStartTime = os.clock()
    attackTimeline.currentAttackType = 'heavyAttack'
end

-- Send parry input
function CombatController.sendParry(direction: 'left' | 'right' | 'high' | 'low')
    local character = localPlayer.Character
    if not character then
        return
    end

    local seq = nextSequenceNumber
    nextSequenceNumber += 1

    local input: CombatTypes.CombatInput = {
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = seq,
        clientTimestamp = os.clock() * 1000,
        inputType = 'parry',
        attackIndex = nil,
        comboStep = nil,
        parryDirection = direction,
        dodgeDirection = nil,
        targetId = nil,
    }

    pendingInputs[seq] = input
    CombatController.fireInput(input)
end

-- Send dodge input
function CombatController.sendDodge(direction: 'forward' | 'backward' | 'left' | 'right' | Vector3)
    local character = localPlayer.Character
    if not character then
        return
    end

    local seq = nextSequenceNumber
    nextSequenceNumber += 1

    local dodgeDir: 'forward' | 'backward' | 'left' | 'right' = 'backward'
    if
        direction == 'forward'
        or direction == 'backward'
        or direction == 'left'
        or direction == 'right'
    then
        dodgeDir = direction
    end

    local input: CombatTypes.CombatInput = {
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = seq,
        clientTimestamp = os.clock() * 1000,
        inputType = 'dodge',
        attackIndex = nil,
        comboStep = nil,
        parryDirection = nil,
        dodgeDirection = dodgeDir,
        targetId = nil,
        cancelSource = nil,
    }

    pendingInputs[seq] = input
    CombatController.fireInput(input)
end

-- Send dodge cancel input (dodge from attack/parry/block recovery)
function CombatController.sendDodgeCancel(
    source: 'attack' | 'parry' | 'block',
    direction: 'forward' | 'backward' | 'left' | 'right'?
)
    local character = localPlayer.Character
    if not character then
        return
    end

    local seq = nextSequenceNumber
    nextSequenceNumber += 1

    local dodgeDir: 'forward' | 'backward' | 'left' | 'right' = direction or 'backward'

    local input: CombatTypes.CombatInput = {
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = seq,
        clientTimestamp = os.clock() * 1000,
        inputType = 'dodge_cancel',
        attackIndex = nil,
        comboStep = nil,
        parryDirection = nil,
        dodgeDirection = dodgeDir,
        targetId = nil,
        cancelSource = source,
    }

    pendingInputs[seq] = input
    CombatController.fireInput(input)
    print(string.format('[CombatController] Dodge Cancel: from %s', source))
end

-- Fire input to server
function CombatController.fireInput(input: CombatTypes.CombatInput)
    if not isInputEnabled then
        return
    end

    local combatInputRemote = RemoteRegistry.getRemoteEvent('COMBAT_INPUT')
    combatInputRemote:FireServer(input)
end

-- Handle result from server
function CombatController.onCombatResult(result: CombatTypes.CombatInputResult)
    -- Remove from pending inputs
    pendingInputs[result.sequenceNumber] = nil

    if not result.accepted then
        warn(
            string.format(
                '[CombatController] Input rejected: %s, seq=%s',
                result.rejectedReason,
                tostring(result.sequenceNumber)
            )
        )

        -- Local feedback for cancel rejections
        if result.rejectedReason and string.find(result.rejectedReason, 'cancel_') then
            local feedback: CombatTypes.CombatEffect = {
                type = 'cancel_rejected',
                intensity = 0.5,
                durationSeconds = 0.1,
            }
            CombatController.triggerEffect(feedback)
        end

        -- If rejected during windup, reset local timeline
        if attackTimeline.isAttacking and attackTimeline.currentPhase == 'windup' then
            attackTimeline.isAttacking = false
            attackTimeline.currentPhase = 'idle'
        end
        return
    end

    -- Handle accepted input
    CombatController.handleAcceptedInput(result)
end

-- Handle accepted input (for VFX/SFX/effects)
function CombatController.handleAcceptedInput(result: CombatTypes.CombatInputResult)
    -- Trigger effects based on outcome
    for _, effect in ipairs(result.effects) do
        CombatController.triggerEffect(effect)
    end
end

-- Trigger client-side effect
function CombatController.triggerEffect(effect: CombatTypes.CombatEffect)
    if effect.type == 'parry_flash' then
        print('[CombatController] Parry flash effect')
    elseif effect.type == 'screen_shake' then
        print('[CombatController] Screen shake effect')
    elseif effect.type == 'hit_stop' then
        print('[CombatController] Hit stop effect')
    elseif effect.type == 'stagger' then
        print('[CombatController] Stagger effect')
    elseif effect.type == 'invuln_flash' then
        print('[CombatController] Invuln flash effect')
    elseif effect.type == 'cancel_rejected' then
        print('[CombatController] Cancel rejected feedback')
    elseif effect.type == 'cancel_accepted' then
        print('[CombatController] Cancel accepted feedback')
    end
end

-- Enable/disable input
function CombatController.setInputEnabled(enabled: boolean)
    isInputEnabled = enabled
end

-- Get current attack phase (for debugging)
function CombatController.getCurrentPhase(): string
    return attackTimeline.currentPhase
end

-- Get pending inputs count (for debugging)
function CombatController.getPendingInputsCount(): number
    local count = 0
    for _ in pairs(pendingInputs) do
        count += 1
    end
    return count
end

-- Get debug info
function CombatController.getDebugInfo(): { [string]: any }
    return {
        isAttacking = attackTimeline.isAttacking,
        currentPhase = attackTimeline.currentPhase,
        currentWeapon = attackTimeline.currentWeaponId,
        attackType = attackTimeline.currentAttackType,
        pendingInputs = CombatController.getPendingInputsCount(),
    }
end

return CombatController
