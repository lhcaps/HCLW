--[[
    CombatInputController - unified gameplay combat/body interaction bindings.
    Server stays authoritative for combat, dodge cancel, carry, and grip outcomes.
]]

local Players = game:GetService('Players')
local ReplicatedStorage = game:GetService('ReplicatedStorage')
local UserInputService = game:GetService('UserInputService')
local RunService = game:GetService('RunService')

local InputConfig = require(script.Parent.Parent.Parent.Shared.Config.InputConfig)
local DebugInputTracker = require(script.Parent.Parent.Input.DebugInputTracker)
local Shared = require(script.Parent.CombatControllerShared)
local MovementController = require(script.Parent.MovementController)

local SWORD_TEMPLATE_NAME = 'SwordOfLight'
local slashAnimationAssetId = ''

local RIGHT_HAND_NAMES = { 'RightHand', 'Right Arm' }
local GRIP_OFFSET = CFrame.new(0, -0.5, -1.25) * CFrame.Angles(0, math.rad(90), math.rad(0))

local CombatInputController = {}

local localPlayer = Players.LocalPlayer
local equippedMotor: Motor6D? = nil
local equippedTool: Tool? = nil
local slashTrack: AnimationTrack? = nil
local inputBeganConnection: RBXScriptConnection? = nil
local inputEndedConnection: RBXScriptConnection? = nil
local charAddedConnection: RBXScriptConnection? = nil
local charRemovingConnection: RBXScriptConnection? = nil
local initialized = false

local rightMouseHeld = false
local primaryHeld = false
local defenseHeld = false
local blockActive = false
local defenseStartedAt = -math.huge
local lastPrimarySentAt = -math.huge
local DEFENSE_BLOCK_HOLD_SECONDS = 0.16

local function createPlaceholderSwordTool(): Tool
    local tool = Instance.new('Tool')
    tool.Name = SWORD_TEMPLATE_NAME
    tool.RequiresHandle = true
    tool.CanBeDropped = false

    local handle = Instance.new('Part')
    handle.Name = 'Handle'
    handle.Size = Vector3.new(0.3, 4.5, 0.45)
    handle.Color = Color3.fromRGB(182, 240, 255)
    handle.Material = Enum.Material.Neon
    handle.CanCollide = false
    handle.Massless = true
    handle.Parent = tool

    local guard = Instance.new('Part')
    guard.Name = 'Guard'
    guard.Size = Vector3.new(1.4, 0.2, 0.35)
    guard.Color = Color3.fromRGB(250, 215, 120)
    guard.Material = Enum.Material.SmoothPlastic
    guard.CanCollide = false
    guard.Massless = true
    guard.Parent = tool

    local weld = Instance.new('WeldConstraint')
    weld.Part0 = handle
    weld.Part1 = guard
    weld.Parent = handle

    guard.CFrame = handle.CFrame * CFrame.new(0, -1.6, 0)

    local trailAttachment0 = Instance.new('Attachment')
    trailAttachment0.Position = Vector3.new(0, 2.1, 0)
    trailAttachment0.Parent = handle

    local trailAttachment1 = Instance.new('Attachment')
    trailAttachment1.Position = Vector3.new(0, -1.8, 0)
    trailAttachment1.Parent = handle

    local trail = Instance.new('Trail')
    trail.Color = ColorSequence.new(Color3.fromRGB(160, 240, 255), Color3.fromRGB(255, 255, 255))
    trail.LightEmission = 0.8
    trail.Lifetime = 0.08
    trail.Attachment0 = trailAttachment0
    trail.Attachment1 = trailAttachment1
    trail.Enabled = false
    trail.Parent = handle

    return tool
end

local function getRightHand(character: Model): BasePart?
    for _, name in ipairs(RIGHT_HAND_NAMES) do
        local inst = character:FindFirstChild(name)
        if inst and inst:IsA('BasePart') then
            return inst
        end
    end
    return nil
end

local function getOrCreateAnimator(humanoid: Humanoid): Animator
    local existing = humanoid:FindFirstChildOfClass('Animator')
    if existing then
        return existing
    end
    local animator = Instance.new('Animator')
    animator.Parent = humanoid
    return animator
end

local function stopSlashPreview()
    if slashTrack then
        slashTrack:Stop(0.08)
        slashTrack = nil
    end
end

local function setSwordTrailEnabled(enabled: boolean)
    local trailParent = if equippedTool then equippedTool:FindFirstChild('Handle') else nil
    if trailParent and trailParent:IsA('BasePart') then
        local trail = trailParent:FindFirstChildOfClass('Trail')
        if trail then
            trail.Enabled = enabled
        end
    end
end

local function playSlashPreview()
    setSwordTrailEnabled(true)
    task.delay(0.12, function()
        setSwordTrailEnabled(false)
    end)

    if slashAnimationAssetId == '' or slashAnimationAssetId == 'rbxassetid://0' then
        return
    end

    local character = localPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass('Humanoid')
    if not humanoid then
        return
    end

    local animation = Instance.new('Animation')
    animation.AnimationId = slashAnimationAssetId

    local animator = getOrCreateAnimator(humanoid)
    stopSlashPreview()
    local track = animator:LoadAnimation(animation)
    track.Priority = Enum.AnimationPriority.Action
    track:Play(0.05, 1, 1)
    slashTrack = track
end

local function clearVisuals()
    stopSlashPreview()
    setSwordTrailEnabled(false)
    if equippedMotor then
        equippedMotor:Destroy()
        equippedMotor = nil
    end
    if equippedTool then
        if equippedTool.Parent then
            equippedTool:Destroy()
        end
        equippedTool = nil
    end
end

local function resolveTemplate(): Instance?
    local root = ReplicatedStorage:FindFirstChild(SWORD_TEMPLATE_NAME)
    if not root then
        return createPlaceholderSwordTool()
    end
    if root:IsA('Tool') or root:IsA('Model') then
        return root
    end
    if root:IsA('Folder') then
        for _, descendant in root:GetDescendants() do
            if descendant:IsA('Tool') then
                return descendant
            end
        end
        local model = root:FindFirstChildWhichIsA('Model', false)
        if model then
            return model
        end
    end
    warn(
        `[CombatInputController] {SWORD_TEMPLATE_NAME} must be Tool, Model, or Folder containing one`
    )
    return nil
end

local function attachSword(character: Model, remainingAttempts: number?)
    clearVisuals()

    local template = resolveTemplate()
    if not template then
        return
    end

    local humanoid = character:FindFirstChildOfClass('Humanoid')
    local rightHand = getRightHand(character)
    if not rightHand or not humanoid then
        local attemptsLeft = remainingAttempts or 0
        if attemptsLeft > 0 then
            task.delay(0.2, function()
                if character.Parent then
                    attachSword(character, attemptsLeft - 1)
                end
            end)
            return
        end

        warn('[CombatInputController] Character needs Humanoid + RightHand/Right Arm')
        return
    end

    if template:IsA('Tool') then
        local tool = template:Clone() :: Tool
        tool.Parent = character
        humanoid:EquipTool(tool)
        equippedTool = tool
        return
    end

    local model = template:Clone() :: Model
    model.Parent = character

    local handle = model:FindFirstChild('Handle', true)
    if not handle or not handle:IsA('BasePart') then
        handle = model:FindFirstChildWhichIsA('BasePart', true)
    end
    if not handle or not handle:IsA('BasePart') then
        warn('[CombatInputController] Sword model needs a BasePart (ideally named Handle)')
        model:Destroy()
        return
    end

    for _, descendant in model:GetDescendants() do
        if descendant:IsA('BasePart') then
            descendant.CanCollide = false
            descendant.Massless = true
        end
    end

    handle.CFrame = rightHand.CFrame * GRIP_OFFSET

    local motor = Instance.new('Motor6D')
    motor.Name = 'SwordWeld'
    motor.Part0 = rightHand
    motor.Part1 = handle
    motor.C0 = rightHand.CFrame:Inverse() * handle.CFrame
    motor.C1 = CFrame.new()
    motor.Parent = rightHand
    equippedMotor = motor
end

local function onCharacterRemoving()
    clearVisuals()
end

local function onCharacterAdded(character: Model)
    task.defer(function()
        attachSword(character, 8)
    end)
end

local function getDodgeDirection(): 'forward' | 'backward' | 'left' | 'right'
    local moveDir = Shared.getMovementDirection()
    if moveDir.Magnitude > 0 then
        return Shared.getDirectionLabel(moveDir)
    end
    return 'backward'
end

local function trySendDodgeCancel(): (boolean, 'attack' | 'feint'?)
    local currentPhase = Shared.getCurrentPhase()
    if currentPhase == 'neutral' then
        return false, nil
    end

    local cancelSource: 'attack' | 'feint' = if currentPhase == 'exit' then 'feint' else 'attack'
    Shared.sendDodgeCancel(cancelSource, getDodgeDirection())
    return true, cancelSource
end

local function shouldAllowFeintAttempt(): boolean
    local phase = Shared.getCurrentPhase()
    return phase == 'startup' or phase == 'preCommit'
end

local function sendPrimaryAction()
    if MovementController.isAirborneLike() then
        DebugInputTracker.record('M1', 'air_attack')
        Shared.sendAirAttack()
        playSlashPreview()
        lastPrimarySentAt = os.clock()
        return
    end

    DebugInputTracker.record('M1', 'light_attack')
    Shared.sendAttack()
    playSlashPreview()
    lastPrimarySentAt = os.clock()
end

local function canAutoChainPrimary(now: number): boolean
    if now - lastPrimarySentAt < 0.08 then
        return false
    end

    if Shared.getPendingInputsCount() > 0 then
        return false
    end

    local phase = Shared.getCurrentPhase()
    return phase == 'neutral' or phase == 'recovery' or phase == 'lateRecovery' or phase == 'exit'
end

local function onInputBegan(input: InputObject, gameProcessed: boolean)
    if gameProcessed or not Shared.getInputEnabled() or not localPlayer.Character then
        return
    end

    local now = os.clock()

    if input.UserInputType == InputConfig.combat.primary then
        primaryHeld = true
        DebugInputTracker.setHeld('M1', true)
        sendPrimaryAction()
        return
    end

    if input.UserInputType == InputConfig.combat.feint then
        rightMouseHeld = true
        DebugInputTracker.setHeld('M2', true)

        if MovementController.isAirborneLike() then
            DebugInputTracker.record('M2', 'downslam')
            Shared.sendDownslam()
            MovementController.applyLocalDownslamVelocity(Shared.getMovementDirection())
            return
        end

        if shouldAllowFeintAttempt() then
            DebugInputTracker.record('M2', 'feint')
            Shared.sendFeint()
        end
        return
    end

    if input.KeyCode == InputConfig.movement.dodge then
        if MovementController.isAirborneLike() then
            DebugInputTracker.record('Q', 'air_dash')
            MovementController.sendAirDash(Shared.getMovementDirection())
            return
        end

        if rightMouseHeld then
            local cancelled, cancelSource = trySendDodgeCancel()
            if cancelled then
                DebugInputTracker.record(
                    'Q',
                    if cancelSource == 'feint' then 'feint_dash' else 'dodge_cancel'
                )
                return
            end
        end

        DebugInputTracker.record('Q', 'dash_dodge')
        Shared.sendDodge(getDodgeDirection())
        return
    end

    if input.KeyCode == InputConfig.combat.interact then
        DebugInputTracker.record('E', 'interact')
        Shared.sendInteract(Shared.getNearestInteractable())
        return
    end

    if input.KeyCode == InputConfig.combat.critical then
        DebugInputTracker.record('R', 'heavy_attack')
        Shared.sendCritical()
        return
    end

    if input.KeyCode == InputConfig.combat.defense then
        if not MovementController.isAirborneLike() then
            defenseHeld = true
            defenseStartedAt = now
            blockActive = false
            DebugInputTracker.setHeld('F', true)
            DebugInputTracker.record('F', 'parry')
            Shared.sendParry('high')
        end
        return
    end

    if input.KeyCode == InputConfig.combat.carry then
        DebugInputTracker.record('V', 'carry')
        Shared.sendCarryBody()
        return
    end

    if input.KeyCode == InputConfig.combat.grip then
        DebugInputTracker.record('B', 'grip')
        Shared.sendGripBody()
        return
    end

    if input.KeyCode == InputConfig.combat.vent then
        DebugInputTracker.record('G', 'vent')
        Shared.sendVent()
    end
end

local function onInputEnded(input: InputObject, _gameProcessed: boolean)
    if input.UserInputType == InputConfig.combat.primary then
        primaryHeld = false
        DebugInputTracker.setHeld('M1', false)
        return
    end

    if input.KeyCode == InputConfig.combat.defense then
        defenseHeld = false
        DebugInputTracker.setHeld('F', false)
        if blockActive then
            DebugInputTracker.record('F(release)', 'block_off')
            Shared.sendBlockOff()
            blockActive = false
        end
        return
    end

    if input.UserInputType == InputConfig.combat.feint then
        rightMouseHeld = false
        DebugInputTracker.setHeld('M2', false)
    end
end

function CombatInputController.init()
    if initialized then
        return
    end
    initialized = true

    Shared.init()

    if charRemovingConnection then
        charRemovingConnection:Disconnect()
    end
    charRemovingConnection = localPlayer.CharacterRemoving:Connect(onCharacterRemoving)

    if charAddedConnection then
        charAddedConnection:Disconnect()
    end
    charAddedConnection = localPlayer.CharacterAdded:Connect(onCharacterAdded)

    if inputBeganConnection then
        inputBeganConnection:Disconnect()
    end
    inputBeganConnection = UserInputService.InputBegan:Connect(onInputBegan)

    if inputEndedConnection then
        inputEndedConnection:Disconnect()
    end
    inputEndedConnection = UserInputService.InputEnded:Connect(onInputEnded)

    RunService.RenderStepped:Connect(function()
        if
            defenseHeld
            and not blockActive
            and os.clock() - defenseStartedAt >= DEFENSE_BLOCK_HOLD_SECONDS
        then
            DebugInputTracker.record('F(hold)', 'block_on')
            Shared.sendBlockOn()
            blockActive = true
        end

        if not primaryHeld or not Shared.getInputEnabled() or not localPlayer.Character then
            return
        end

        local now = os.clock()
        if canAutoChainPrimary(now) then
            sendPrimaryAction()
        end
    end)

    if localPlayer.Character then
        onCharacterAdded(localPlayer.Character)
    end
end

function CombatInputController.setSlashAnimationId(assetId: string)
    slashAnimationAssetId = assetId
end

return CombatInputController
