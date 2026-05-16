local Players = game:GetService('Players')
local ReplicatedStorage = game:GetService('ReplicatedStorage')
local RunService = game:GetService('RunService')
local TestService = game:GetService('TestService')
local Workspace = game:GetService('Workspace')

local RemoteRegistry = require(script.Parent.Parent.Shared.Net.RemoteRegistry)
local ActionGraph = require(script.Parent.Combat.ActionGraph)
local CombatTagService = require(script.Parent.Combat.CombatTagService)
local DevHarness = require(script.Parent.DevHarness)
local BodyInteractionService = require(script.Parent.Services.BodyInteractionService)
local CombatService = require(script.Parent.Services.CombatService)
local DodgeSystem = require(script.Parent.Movement.DodgeSystem)
local LocomotionStateMachine = require(script.Parent.Movement.LocomotionStateMachine)
local ParryStateMachine = require(script.Parent.Systems.ParryStateMachine)
local PostureSystem = require(script.Parent.Systems.PostureSystem)
local StaminaSystem = require(script.Parent.Systems.StaminaSystem)

local PlaytestSceneService = {}

local initialized = false
local aiConnection: RBXScriptConnection? = nil
local ROOT_FOLDER_NAME = 'HCLW_Playtest'
local SWORD_TEMPLATE_NAME = 'SwordOfLight'

type DummyBehavior =
    'neutral'
    | 'attack'
    | 'auto_parry'
    | 'auto_block'
    | 'auto_dodge'
    | 'mixed'
    | 'knocked'

type DummyController = {
    model: Model,
    behavior: DummyBehavior,
    weaponId: string,
    nextAttackAt: number,
    nextReactionAt: number,
    reactionCycle: number,
    focusTargetId: string?,
    lastDecision: string,
    statusLabel: TextLabel?,
}

local dummyControllers: { [string]: DummyController } = {}

local function getRootFolder(): Folder
    local existing = Workspace:FindFirstChild(ROOT_FOLDER_NAME)
    if existing and existing:IsA('Folder') then
        return existing
    end

    local folder = Instance.new('Folder')
    folder.Name = ROOT_FOLDER_NAME
    folder.Parent = Workspace
    return folder
end

local function clearRootFolder()
    local existing = Workspace:FindFirstChild(ROOT_FOLDER_NAME)
    if existing then
        existing:Destroy()
    end
end

local function clearDummyControllers()
    for characterId in pairs(dummyControllers) do
        CombatService.clearSyntheticState(characterId)
        ActionGraph.clearState(characterId)
        CombatTagService.clearState(characterId)
        ParryStateMachine.clearState(characterId)
        PostureSystem.clearState(characterId)
        StaminaSystem.clearState(characterId)
        LocomotionStateMachine.clearState(characterId)
        DodgeSystem.clearState(characterId)
        BodyInteractionService.clearState(characterId)
        dummyControllers[characterId] = nil
    end
end

local function getBehaviorColor(behavior: DummyBehavior): Color3
    if behavior == 'attack' then
        return Color3.fromRGB(197, 96, 96)
    end
    if behavior == 'auto_parry' then
        return Color3.fromRGB(86, 156, 228)
    end
    if behavior == 'auto_block' then
        return Color3.fromRGB(212, 178, 92)
    end
    if behavior == 'auto_dodge' then
        return Color3.fromRGB(99, 203, 176)
    end
    if behavior == 'mixed' then
        return Color3.fromRGB(166, 109, 207)
    end
    if behavior == 'knocked' then
        return Color3.fromRGB(142, 142, 142)
    end
    return Color3.fromRGB(115, 123, 142)
end

local function getBehaviorDisplayName(behavior: DummyBehavior): string
    if behavior == 'attack' then
        return 'Attack Dummy'
    end
    if behavior == 'auto_parry' then
        return 'Parry Dummy'
    end
    if behavior == 'auto_block' then
        return 'Block Dummy'
    end
    if behavior == 'auto_dodge' then
        return 'Dodge Dummy'
    end
    if behavior == 'mixed' then
        return 'Mixed Dummy'
    end
    if behavior == 'knocked' then
        return 'Knocked Dummy'
    end
    return 'Neutral Dummy'
end

local function createPart(
    parent: Instance,
    name: string,
    size: Vector3,
    cframe: CFrame,
    color: Color3,
    material: Enum.Material,
    transparency: number?
): Part
    local part = Instance.new('Part')
    part.Name = name
    part.Size = size
    part.CFrame = cframe
    part.Color = color
    part.Material = material
    part.Transparency = transparency or 0
    part.Anchored = true
    part.CanCollide = true
    part.TopSurface = Enum.SurfaceType.Smooth
    part.BottomSurface = Enum.SurfaceType.Smooth
    part.Parent = parent
    return part
end

local function addSign(parent: Instance, adornee: BasePart, title: string, subtitle: string)
    local billboard = Instance.new('BillboardGui')
    billboard.Name = 'Sign'
    billboard.Size = UDim2.fromOffset(180, 52)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 4.5, 0)
    billboard.AlwaysOnTop = true
    billboard.Adornee = adornee
    billboard.Parent = parent

    local titleLabel = Instance.new('TextLabel')
    titleLabel.Size = UDim2.fromScale(1, 0.58)
    titleLabel.BackgroundTransparency = 1
    titleLabel.Text = title
    titleLabel.TextColor3 = Color3.fromRGB(236, 247, 255)
    titleLabel.TextScaled = true
    titleLabel.Font = Enum.Font.GothamBold
    titleLabel.Parent = billboard

    local subtitleLabel = Instance.new('TextLabel')
    subtitleLabel.Size = UDim2.fromScale(1, 0.42)
    subtitleLabel.Position = UDim2.fromScale(0, 0.58)
    subtitleLabel.BackgroundTransparency = 1
    subtitleLabel.Text = subtitle
    subtitleLabel.TextColor3 = Color3.fromRGB(151, 182, 214)
    subtitleLabel.TextScaled = true
    subtitleLabel.Font = Enum.Font.Gotham
    subtitleLabel.Parent = billboard
end

local function addDummyStatusSign(
    parent: Instance,
    adornee: BasePart,
    title: string,
    subtitle: string
): TextLabel
    local billboard = Instance.new('BillboardGui')
    billboard.Name = 'DummyStatus'
    billboard.Size = UDim2.fromOffset(220, 60)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 4.8, 0)
    billboard.AlwaysOnTop = true
    billboard.Adornee = adornee
    billboard.Parent = parent

    local titleLabel = Instance.new('TextLabel')
    titleLabel.Size = UDim2.new(1, 0, 0, 28)
    titleLabel.BackgroundTransparency = 1
    titleLabel.Text = title
    titleLabel.TextColor3 = Color3.fromRGB(236, 247, 255)
    titleLabel.TextScaled = true
    titleLabel.Font = Enum.Font.GothamBold
    titleLabel.Parent = billboard

    local subtitleLabel = Instance.new('TextLabel')
    subtitleLabel.Size = UDim2.new(1, 0, 0, 30)
    subtitleLabel.Position = UDim2.fromOffset(0, 28)
    subtitleLabel.BackgroundTransparency = 1
    subtitleLabel.Text = subtitle
    subtitleLabel.TextColor3 = Color3.fromRGB(151, 182, 214)
    subtitleLabel.TextScaled = true
    subtitleLabel.Font = Enum.Font.Gotham
    subtitleLabel.Parent = billboard

    return subtitleLabel
end

local function updateDummyTelemetry(controller: DummyController, distanceToTarget: number?)
    local model = controller.model
    local characterId = model.Name
    local humanoid = model:FindFirstChildOfClass('Humanoid')
    local dodgeDebug = DodgeSystem.getDebugInfo(characterId)

    model:SetAttribute('HCLWDummyBehavior', controller.behavior)
    model:SetAttribute('HCLWDummyState', controller.lastDecision)
    model:SetAttribute('HCLWDummyTarget', controller.focusTargetId or '')
    model:SetAttribute('HCLWDummyCombatPhase', ActionGraph.getCurrentPhase(characterId))
    model:SetAttribute('HCLWDummyLocomotionState', LocomotionStateMachine.getCurrentState(characterId))
    model:SetAttribute('HCLWDummyDodgeState', dodgeDebug and dodgeDebug.state or 'idle')
    model:SetAttribute('HCLWDummyBlocking', CombatService.isBlocking(characterId))
    model:SetAttribute('HCLWDummyPostureState', PostureSystem.getPostureState(characterId))
    model:SetAttribute('HCLWDummyDistance', distanceToTarget or -1)
    model:SetAttribute('HCLWDummyHealth', humanoid and math.floor(humanoid.Health + 0.5) or 0)

    if controller.statusLabel then
        controller.statusLabel.Text = string.format(
            '%s | %s',
            controller.focusTargetId or 'no target',
            controller.lastDecision
        )
    end
end

local function registerDummyController(
    model: Model,
    behavior: DummyBehavior,
    weaponId: string,
    statusLabel: TextLabel?
)
    local characterId = model.Name
    model:SetAttribute('HCLWDummyBehavior', behavior)

    CombatService.clearSyntheticState(characterId)
    StaminaSystem.getOrCreateState(characterId, characterId)
    LocomotionStateMachine.getOrCreateState(characterId, characterId)
    DodgeSystem.getOrCreateState(characterId, characterId)
    PostureSystem.getOrCreateState(characterId, characterId, weaponId)

    dummyControllers[characterId] = {
        model = model,
        behavior = behavior,
        weaponId = weaponId,
        nextAttackAt = 0,
        nextReactionAt = 0,
        reactionCycle = 0,
        focusTargetId = nil,
        lastDecision = 'spawned',
        statusLabel = statusLabel,
    }

    updateDummyTelemetry(dummyControllers[characterId], nil)
end

local function getNearestPlayerCharacter(origin: Vector3, maxDistance: number): (Model?, string?)
    local bestCharacter = nil
    local bestId = nil
    local bestDistance = maxDistance

    for _, player in ipairs(Players:GetPlayers()) do
        local character = player.Character
        local root = character and character:FindFirstChild('HumanoidRootPart')
        local humanoid = character and character:FindFirstChildOfClass('Humanoid')
        if character and root and root:IsA('BasePart') and humanoid and humanoid.Health > 0 then
            local distance = (root.Position - origin).Magnitude
            if distance <= bestDistance then
                bestDistance = distance
                bestCharacter = character
                bestId = character.Name
            end
        end
    end

    return bestCharacter, bestId
end

local function getIncomingAttackForTarget(targetId: string)
    for _, player in ipairs(Players:GetPlayers()) do
        local character = player.Character
        if character then
            local pending = CombatService.getPendingAttack(character.Name)
            if pending and pending.targetId == targetId and not pending.resolved then
                return pending
            end
        end
    end
    return nil
end

local function stopBlockingIfNeeded(characterId: string)
    if CombatService.isBlocking(characterId) then
        CombatService.setSyntheticBlockState(characterId, false)
    end
end

local function faceModelTowardTarget(model: Model, targetCharacter: Model?)
    local root = model.PrimaryPart or model:FindFirstChild('HumanoidRootPart')
    local targetRoot = targetCharacter and targetCharacter:FindFirstChild('HumanoidRootPart')
    if
        not root
        or not root:IsA('BasePart')
        or not targetRoot
        or not targetRoot:IsA('BasePart')
    then
        return
    end

    local lookVector = targetRoot.Position - root.Position
    local flattened = Vector3.new(lookVector.X, 0, lookVector.Z)
    if flattened.Magnitude <= 0 then
        return
    end

    model:PivotTo(CFrame.lookAt(root.Position, root.Position + flattened.Unit))
end

local function finalizeDummy(
    controller: DummyController,
    focusTargetId: string?,
    decision: string,
    distanceToTarget: number?
)
    controller.focusTargetId = focusTargetId
    controller.lastDecision = decision
    updateDummyTelemetry(controller, distanceToTarget)
end

local function updateDummyBehavior(controller: DummyController, now: number)
    local model = controller.model
    local root = model.PrimaryPart or model:FindFirstChild('HumanoidRootPart')
    local humanoid = model:FindFirstChildOfClass('Humanoid')
    if not root or not root:IsA('BasePart') or not humanoid or humanoid.Health <= 0 then
        finalizeDummy(controller, nil, 'inactive', nil)
        return
    end

    local incoming = getIncomingAttackForTarget(model.Name)
    local incomingPhase = incoming and ActionGraph.getCurrentPhase(incoming.attackerId) or 'neutral'
    local nearestPlayerCharacter, nearestPlayerId = getNearestPlayerCharacter(root.Position, 22)
    local distanceToTarget = nil

    if nearestPlayerCharacter then
        faceModelTowardTarget(model, nearestPlayerCharacter)
        local targetRoot = nearestPlayerCharacter:FindFirstChild('HumanoidRootPart')
        if targetRoot and targetRoot:IsA('BasePart') then
            distanceToTarget = (targetRoot.Position - root.Position).Magnitude
        end
    end

    if controller.behavior == 'neutral' then
        stopBlockingIfNeeded(model.Name)
        finalizeDummy(controller, nearestPlayerId, 'idle_watch', distanceToTarget)
        return
    end

    if controller.behavior == 'attack' then
        stopBlockingIfNeeded(model.Name)
        if nearestPlayerId and now >= controller.nextAttackAt then
            local ok = CombatService.queueSyntheticAttack(
                model.Name,
                nearestPlayerId,
                controller.weaponId,
                if math.random() < 0.18 then 'heavy_attack' else 'attack'
            )
            if ok then
                controller.nextAttackAt = now + 1.3 + math.random() * 0.9
                finalizeDummy(controller, nearestPlayerId, 'pressure_attack', distanceToTarget)
                return
            end
        end
        finalizeDummy(
            controller,
            nearestPlayerId,
            if nearestPlayerId then 'stalking' else 'no_target',
            distanceToTarget
        )
        return
    end

    if controller.behavior == 'auto_block' then
        CombatService.setSyntheticBlockState(
            model.Name,
            incoming ~= nil and incomingPhase ~= 'neutral'
        )
        finalizeDummy(
            controller,
            nearestPlayerId,
            if incoming ~= nil and incomingPhase ~= 'neutral' then 'react_block' else 'guard_ready',
            distanceToTarget
        )
        return
    end

    if not incoming or now < controller.nextReactionAt then
        if controller.behavior ~= 'auto_block' then
            stopBlockingIfNeeded(model.Name)
        end
        if
            controller.behavior == 'mixed'
            and nearestPlayerId
            and now >= controller.nextAttackAt
        then
            local ok = CombatService.queueSyntheticAttack(
                model.Name,
                nearestPlayerId,
                controller.weaponId,
                'attack'
            )
            if ok then
                controller.nextAttackAt = now + 2 + math.random() * 1.1
                finalizeDummy(controller, nearestPlayerId, 'probe_attack', distanceToTarget)
                return
            end
        end
        finalizeDummy(
            controller,
            nearestPlayerId,
            if nearestPlayerId then 'tracking' else 'waiting',
            distanceToTarget
        )
        return
    end

    if controller.behavior == 'auto_parry' and incomingPhase == 'preCommit' then
        local ok = CombatService.startSyntheticParry(model.Name, 'high')
        if ok then
            controller.nextReactionAt = now + 1.05
            finalizeDummy(controller, nearestPlayerId, 'react_parry', distanceToTarget)
            return
        end
        finalizeDummy(controller, nearestPlayerId, 'parry_read', distanceToTarget)
        return
    end

    if
        controller.behavior == 'auto_dodge'
        and (incomingPhase == 'commit' or incomingPhase == 'active')
    then
        local direction = if math.random() < 0.5 then 'left' else 'right'
        local ok = CombatService.startSyntheticDodge(model.Name, direction)
        if ok then
            controller.nextReactionAt = now + 1.2
            finalizeDummy(controller, nearestPlayerId, 'react_dodge', distanceToTarget)
            return
        end
        finalizeDummy(controller, nearestPlayerId, 'dodge_read', distanceToTarget)
        return
    end

    if controller.behavior == 'mixed' then
        controller.reactionCycle = (controller.reactionCycle % 3) + 1
        local handled = false
        local decision = 'mixed_read'
        if controller.reactionCycle == 1 and incomingPhase == 'preCommit' then
            handled = CombatService.startSyntheticParry(model.Name, 'high')
            decision = 'mixed_parry'
        elseif controller.reactionCycle == 2 then
            CombatService.setSyntheticBlockState(model.Name, incomingPhase ~= 'neutral')
            handled = true
            decision = 'mixed_block'
        elseif incomingPhase == 'commit' or incomingPhase == 'active' then
            handled = CombatService.startSyntheticDodge(
                model.Name,
                if math.random() < 0.5 then 'left' else 'right'
            )
            decision = 'mixed_dodge'
        end

        if handled then
            controller.nextReactionAt = now + 1.15
        end
        finalizeDummy(controller, nearestPlayerId, decision, distanceToTarget)
        return
    end

    finalizeDummy(controller, nearestPlayerId, 'idle', distanceToTarget)
end

local function ensureAiLoop()
    if aiConnection then
        return
    end

    aiConnection = RunService.Heartbeat:Connect(function()
        local now = os.clock()
        for characterId, controller in pairs(dummyControllers) do
            if controller.model.Parent == nil then
                CombatService.clearSyntheticState(characterId)
                dummyControllers[characterId] = nil
            else
                updateDummyBehavior(controller, now)
            end
        end
    end)
end

local function createArenaShell(
    parent: Instance,
    name: string,
    center: Vector3,
    width: number,
    depth: number
)
    local model = Instance.new('Model')
    model.Name = name
    model.Parent = parent

    local floor = createPart(
        model,
        'Floor',
        Vector3.new(width, 1, depth),
        CFrame.new(center),
        Color3.fromRGB(42, 48, 57),
        Enum.Material.Concrete
    )

    local wallColor = Color3.fromRGB(25, 30, 38)
    local accentColor = Color3.fromRGB(95, 160, 225)
    local halfWidth = width * 0.5
    local halfDepth = depth * 0.5
    local wallHeight = 18
    local wallThickness = 2

    createPart(
        model,
        'NorthWall',
        Vector3.new(width, wallHeight, wallThickness),
        CFrame.new(center + Vector3.new(0, wallHeight * 0.5, -halfDepth)),
        wallColor,
        Enum.Material.Slate
    )
    createPart(
        model,
        'SouthWall',
        Vector3.new(width, wallHeight, wallThickness),
        CFrame.new(center + Vector3.new(0, wallHeight * 0.5, halfDepth)),
        wallColor,
        Enum.Material.Slate
    )
    createPart(
        model,
        'WestWall',
        Vector3.new(wallThickness, wallHeight, depth),
        CFrame.new(center + Vector3.new(-halfWidth, wallHeight * 0.5, 0)),
        wallColor,
        Enum.Material.Slate
    )
    createPart(
        model,
        'EastWall',
        Vector3.new(wallThickness, wallHeight, depth),
        CFrame.new(center + Vector3.new(halfWidth, wallHeight * 0.5, 0)),
        wallColor,
        Enum.Material.Slate
    )

    createPart(
        model,
        'SpawnPad',
        Vector3.new(8, 0.4, 8),
        CFrame.new(center + Vector3.new(0, 0.8, depth * 0.24)),
        Color3.fromRGB(106, 189, 240),
        Enum.Material.Neon,
        0.2
    )

    createPart(
        model,
        'CenterMark',
        Vector3.new(10, 0.2, 10),
        CFrame.new(center + Vector3.new(0, 0.65, 0)),
        accentColor,
        Enum.Material.Neon,
        0.35
    )

    addSign(model, floor, name, 'assetless playtest zone')
    return model, floor
end

local function createDummy(
    parent: Instance,
    name: string,
    rootCFrame: CFrame,
    tint: Color3,
    heightScale: number,
    displayName: string,
    behavior: DummyBehavior,
    weaponId: string?
): Model
    local model = Instance.new('Model')
    model.Name = name
    model:SetAttribute('HCLWCombatTarget', behavior ~= 'knocked')
    model.Parent = parent

    local root = Instance.new('Part')
    root.Name = 'HumanoidRootPart'
    root.Size = Vector3.new(2.4, 2.4, 1.2)
    root.CFrame = rootCFrame
    root.Color = tint
    root.Material = Enum.Material.SmoothPlastic
    root.Anchored = true
    root.Parent = model

    local torso = Instance.new('Part')
    torso.Name = 'Torso'
    torso.Size = Vector3.new(3, 4.2 * heightScale, 1.6)
    torso.CFrame = rootCFrame * CFrame.new(0, 2.4 * heightScale, 0)
    torso.Color = tint
    torso.Material = Enum.Material.SmoothPlastic
    torso.Anchored = true
    torso.Parent = model

    local head = Instance.new('Part')
    head.Name = 'Head'
    head.Size = Vector3.new(2.2, 2.2, 2.2)
    head.CFrame = torso.CFrame * CFrame.new(0, torso.Size.Y * 0.5 + 1.3, 0)
    head.Color = Color3.fromRGB(235, 231, 222)
    head.Material = Enum.Material.SmoothPlastic
    head.Anchored = true
    head.Parent = model

    local humanoid = Instance.new('Humanoid')
    humanoid.NameDisplayDistance = 0
    humanoid.HealthDisplayDistance = 0
    humanoid.DisplayName = displayName
    humanoid.MaxHealth = 100
    humanoid.Health = 100
    humanoid.Parent = model

    model.PrimaryPart = root

    local marker = Instance.new('SelectionBox')
    marker.Color3 = Color3.fromRGB(255, 217, 120)
    marker.LineThickness = 0.03
    marker.Adornee = torso
    marker.Parent = model

    local statusLabel =
        addDummyStatusSign(model, head, displayName, string.format('%s | %s', name, behavior))
    if behavior == 'knocked' then
        model:SetAttribute('HCLWDummyBehavior', behavior)
        model:SetAttribute('HCLWDummyState', 'knocked')
        model:SetAttribute('HCLWDummyCombatPhase', 'neutral')
        model:SetAttribute('HCLWDummyLocomotionState', 'idle')
        model:SetAttribute('HCLWDummyDodgeState', 'idle')
        BodyInteractionService.markKnocked(model)
    else
        registerDummyController(model, behavior, weaponId or 'sword_basic', statusLabel)
    end
    return model
end

local function ensurePlaceholderSwordTemplate()
    local existing = ReplicatedStorage:FindFirstChild(SWORD_TEMPLATE_NAME)
    if existing and existing:IsA('Tool') then
        return existing
    end

    if existing then
        existing:Destroy()
    end

    local tool = Instance.new('Tool')
    tool.Name = SWORD_TEMPLATE_NAME
    tool.RequiresHandle = true
    tool.CanBeDropped = false
    tool.Parent = ReplicatedStorage

    local handle = Instance.new('Part')
    handle.Name = 'Handle'
    handle.Size = Vector3.new(0.28, 4.8, 0.42)
    handle.Color = Color3.fromRGB(179, 237, 255)
    handle.Material = Enum.Material.Neon
    handle.CanCollide = false
    handle.Massless = true
    handle.Parent = tool

    local guard = Instance.new('Part')
    guard.Name = 'Guard'
    guard.Size = Vector3.new(1.5, 0.24, 0.35)
    guard.Color = Color3.fromRGB(255, 216, 120)
    guard.Material = Enum.Material.SmoothPlastic
    guard.CanCollide = false
    guard.Massless = true
    guard.CFrame = handle.CFrame * CFrame.new(0, -1.6, 0)
    guard.Parent = tool

    local weld = Instance.new('WeldConstraint')
    weld.Part0 = handle
    weld.Part1 = guard
    weld.Parent = handle

    local topAttachment = Instance.new('Attachment')
    topAttachment.Position = Vector3.new(0, 2.2, 0)
    topAttachment.Parent = handle

    local bottomAttachment = Instance.new('Attachment')
    bottomAttachment.Position = Vector3.new(0, -1.9, 0)
    bottomAttachment.Parent = handle

    local trail = Instance.new('Trail')
    trail.Color = ColorSequence.new(Color3.fromRGB(182, 241, 255), Color3.fromRGB(255, 255, 255))
    trail.LightEmission = 0.9
    trail.Lifetime = 0.08
    trail.Enabled = false
    trail.Attachment0 = topAttachment
    trail.Attachment1 = bottomAttachment
    trail.Parent = handle

    return tool
end

local function teleportPlayersTo(targetCFrame: CFrame)
    for _, player in ipairs(Players:GetPlayers()) do
        local character = player.Character
        local root = character and character:FindFirstChild('HumanoidRootPart')
        if root and root:IsA('BasePart') then
            root.CFrame = targetCFrame
        end
    end
end

local function getSpawnOriginFromPlayer(player: Player?): CFrame
    local character = player and player.Character
    local root = character and character:FindFirstChild('HumanoidRootPart')
    if root and root:IsA('BasePart') then
        return root.CFrame
    end
    return CFrame.new(0, 4, 12)
end

local function nextDummyName(behavior: DummyBehavior): string
    local suffix = 1
    repeat
        local candidate = string.format('%s_%d', behavior, suffix)
        if not dummyControllers[candidate] and Workspace:FindFirstChild(candidate, true) == nil then
            return candidate
        end
        suffix += 1
    until false
end

function PlaytestSceneService.spawnDummy(
    behavior: DummyBehavior,
    count: number?,
    originCFrame: CFrame?
): { Model }
    ensurePlaceholderSwordTemplate()

    local rootFolder = getRootFolder()
    local dummyFolder = rootFolder:FindFirstChild('FreeSpawnDummies')
    if not dummyFolder then
        dummyFolder = Instance.new('Folder')
        dummyFolder.Name = 'FreeSpawnDummies'
        dummyFolder.Parent = rootFolder
    end

    local amount = math.max(1, count or 1)
    local created: { Model } = {}
    local baseCFrame = originCFrame or CFrame.new(0, 4, -8)

    for index = 1, amount do
        local column = (index - 1) % 3
        local row = math.floor((index - 1) / 3)
        local offset = Vector3.new((column - 1) * 5, 0, -10 - row * 5)
        local model = createDummy(
            dummyFolder,
            nextDummyName(behavior),
            baseCFrame * CFrame.new(offset),
            getBehaviorColor(behavior),
            behavior == 'mixed' and 1.05 or 1,
            getBehaviorDisplayName(behavior),
            behavior
        )
        table.insert(created, model)
    end

    return created
end

local function buildCombatScene(rootFolder: Folder)
    local center = Vector3.new(0, 0, 0)
    local arena = createArenaShell(rootFolder, 'CombatRoom', center, 72, 72)
    createDummy(
        arena,
        'NeutralDummy_A',
        CFrame.new(center + Vector3.new(0, 1.2, -10)),
        getBehaviorColor('neutral'),
        1,
        getBehaviorDisplayName('neutral'),
        'neutral'
    )
    createDummy(
        arena,
        'AttackDummy_A',
        CFrame.new(center + Vector3.new(-9, 1.2, -16)),
        getBehaviorColor('attack'),
        1,
        getBehaviorDisplayName('attack'),
        'attack'
    )
    createDummy(
        arena,
        'ParryDummy_A',
        CFrame.new(center + Vector3.new(9, 1.2, -16)),
        getBehaviorColor('auto_parry'),
        1,
        getBehaviorDisplayName('auto_parry'),
        'auto_parry'
    )
    createDummy(
        arena,
        'BlockDummy_A',
        CFrame.new(center + Vector3.new(-16, 1.2, -6)),
        getBehaviorColor('auto_block'),
        1,
        getBehaviorDisplayName('auto_block'),
        'auto_block'
    )
    createDummy(
        arena,
        'DodgeDummy_A',
        CFrame.new(center + Vector3.new(16, 1.2, -6)),
        getBehaviorColor('auto_dodge'),
        1,
        getBehaviorDisplayName('auto_dodge'),
        'auto_dodge'
    )
    createDummy(
        arena,
        'MixedDummy_A',
        CFrame.new(center + Vector3.new(0, 1.2, -22)),
        getBehaviorColor('mixed'),
        1.05,
        getBehaviorDisplayName('mixed'),
        'mixed'
    )

    teleportPlayersTo(CFrame.new(center + Vector3.new(0, 4, 16)))
end

local function buildBossScene(rootFolder: Folder)
    local center = Vector3.new(140, 0, 0)
    local arena, floor = createArenaShell(rootFolder, 'BossRoom', center, 110, 90)

    floor.Color = Color3.fromRGB(31, 25, 33)

    createPart(
        arena,
        'BossDias',
        Vector3.new(18, 1.6, 18),
        CFrame.new(center + Vector3.new(0, 1.3, -18)),
        Color3.fromRGB(82, 55, 104),
        Enum.Material.Slate
    )

    createDummy(
        arena,
        'SilentVerdictJudgeDummy',
        CFrame.new(center + Vector3.new(0, 2.0, -18)),
        getBehaviorColor('attack'),
        1.35,
        'Silent Verdict Judge',
        'attack',
        'axe_basic'
    )

    teleportPlayersTo(CFrame.new(center + Vector3.new(0, 4, 18)))
end

function PlaytestSceneService.clearScene()
    clearDummyControllers()
    BodyInteractionService.clearAll()
    clearRootFolder()
end

function PlaytestSceneService.spawnCombatScene()
    ensurePlaceholderSwordTemplate()
    clearDummyControllers()
    BodyInteractionService.clearAll()
    clearRootFolder()
    local rootFolder = getRootFolder()
    buildCombatScene(rootFolder)
end

function PlaytestSceneService.spawnBossScene()
    ensurePlaceholderSwordTemplate()
    clearDummyControllers()
    BodyInteractionService.clearAll()
    clearRootFolder()
    local rootFolder = getRootFolder()
    buildBossScene(rootFolder)
end

function PlaytestSceneService.spawnTestScene(sceneType: string?)
    ensurePlaceholderSwordTemplate()
    clearDummyControllers()
    BodyInteractionService.clearAll()
    clearRootFolder()
    local rootFolder = getRootFolder()

    if sceneType == 'combat' then
        buildCombatScene(rootFolder)
    elseif sceneType == 'boss' then
        buildBossScene(rootFolder)
    else
        buildCombatScene(rootFolder)
        buildBossScene(rootFolder)
    end
end

function PlaytestSceneService.runHarness()
    return DevHarness.runAll()
end

local function executeCommand(player: Player, payload: any): (boolean, string)
    local action = payload.action
    local sceneType = payload.sceneType

    if action == 'spawn_scene' then
        PlaytestSceneService.spawnTestScene(sceneType)
        TestService:Message(
            string.format(
                '[PlaytestSceneService] %s requested scene %s',
                player.Name,
                tostring(sceneType)
            )
        )
        return true, string.format('scene %s ready', tostring(sceneType or 'test'))
    elseif action == 'spawn_dummy' and type(payload.dummyType) == 'string' then
        PlaytestSceneService.spawnDummy(
            payload.dummyType :: DummyBehavior,
            payload.count,
            getSpawnOriginFromPlayer(player)
        )
        return true, string.format('dummy %s spawned', payload.dummyType)
    elseif action == 'clear_scene' then
        PlaytestSceneService.clearScene()
        return true, 'playtest scene cleared'
    elseif action == 'run_harness' then
        local results = PlaytestSceneService.runHarness()
        local passed = 0
        for _, result in ipairs(results) do
            if result.passed then
                passed += 1
            end
        end
        return true, string.format('harness complete (%d/%d passed)', passed, #results)
    end

    return false, string.format('unknown action: %s', tostring(action))
end

local function sendStatus(player: Player, ok: boolean, message: string)
    RemoteRegistry.getRemoteEvent('DEV_SCENE_STATUS'):FireClient(player, {
        ok = ok,
        message = message,
        serverTimestamp = os.clock() * 1000,
    })
end

local function handleCommand(player: Player, payload: any)
    if type(payload) ~= 'table' then
        sendStatus(player, false, 'invalid payload')
        return
    end

    local ok, commandOk, message = pcall(function()
        return executeCommand(player, payload)
    end)

    if not ok then
        warn('[PlaytestSceneService] command failed:', commandOk)
        sendStatus(player, false, tostring(commandOk))
        return
    end

    sendStatus(player, commandOk == true, message or 'done')
end

function PlaytestSceneService.init()
    if initialized then
        return
    end
    initialized = true

    ensurePlaceholderSwordTemplate()
    RemoteRegistry.initialize()
    RemoteRegistry.getRemoteEvent('DEV_SCENE_COMMAND').OnServerEvent:Connect(handleCommand)
    ensureAiLoop()

    print(
        '[PlaytestSceneService] Studio commands ready: require(game.ServerScriptService.Server.PlaytestSceneService).spawnTestScene() / spawnCombatScene() / spawnBossScene() / spawnDummy() / clearScene() / runHarness()'
    )
end

return PlaytestSceneService
