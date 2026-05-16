local Debris = game:GetService('Debris')
local Players = game:GetService('Players')
local TweenService = game:GetService('TweenService')

local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)

local ProceduralCombatPresentation = {}

local localPlayer = Players.LocalPlayer
local initialized = false
local lastDodgeState = 'idle'
local FX_FOLDER_NAME = 'HCLW_CombatFX'

local function getFxFolder(): Folder
    local existing = workspace:FindFirstChild(FX_FOLDER_NAME)
    if existing and existing:IsA('Folder') then
        return existing
    end

    local folder = Instance.new('Folder')
    folder.Name = FX_FOLDER_NAME
    folder.Parent = workspace
    return folder
end

local function getCharacterModel(characterId: string?): Model?
    if not characterId then
        return nil
    end

    local player = Players:FindFirstChild(characterId)
    if player and player:IsA('Player') and player.Character then
        return player.Character
    end

    local direct = workspace:FindFirstChild(characterId, true)
    if direct and direct:IsA('Model') then
        return direct
    end

    for _, descendant in ipairs(workspace:GetDescendants()) do
        if descendant:IsA('Model') and descendant.Name == characterId then
            return descendant
        end
    end

    return nil
end

local function getRootPart(model: Model?): BasePart?
    if not model then
        return nil
    end

    local root = model:FindFirstChild('HumanoidRootPart')
    if root and root:IsA('BasePart') then
        return root
    end

    local primary = model.PrimaryPart
    if primary then
        return primary
    end

    return model:FindFirstChildWhichIsA('BasePart')
end

local function pulseCamera(deltaFov: number, duration: number)
    local camera = workspace.CurrentCamera
    if not camera then
        return
    end

    local baseFov = camera.FieldOfView
    local peakTween = TweenService:Create(
        camera,
        TweenInfo.new(duration * 0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { FieldOfView = baseFov + deltaFov }
    )
    local returnTween = TweenService:Create(
        camera,
        TweenInfo.new(duration * 0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
        { FieldOfView = baseFov }
    )

    peakTween:Play()
    peakTween.Completed:Connect(function()
        returnTween:Play()
    end)
end

local function flashCharacter(model: Model?, color: Color3, duration: number)
    local root = getRootPart(model)
    if not root then
        return
    end

    local highlight = Instance.new('Highlight')
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.FillColor = color
    highlight.FillTransparency = 0.45
    highlight.OutlineColor = Color3.new(1, 1, 1)
    highlight.OutlineTransparency = 0.2
    highlight.Adornee = model
    highlight.Parent = getFxFolder()

    task.delay(duration, function()
        if highlight.Parent then
            highlight:Destroy()
        end
    end)
end

local function joltCharacter(model: Model?, sourceModel: Model?, distance: number, duration: number)
    if not model then
        return
    end

    local offsetDirection = Vector3.new(0, 0, 1)
    local root = getRootPart(model)
    local sourceRoot = getRootPart(sourceModel)
    if root and sourceRoot then
        local delta = root.Position - sourceRoot.Position
        if delta.Magnitude > 0.001 then
            offsetDirection = delta.Unit
        end
    end

    for _, descendant in ipairs(model:GetDescendants()) do
        if descendant:IsA('BasePart') and descendant.Anchored then
            local outTween = TweenService:Create(
                descendant,
                TweenInfo.new(duration * 0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                {
                    CFrame = descendant.CFrame + offsetDirection * distance,
                }
            )
            local returnTween = TweenService:Create(
                descendant,
                TweenInfo.new(duration * 0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
                {
                    CFrame = descendant.CFrame,
                }
            )
            outTween:Play()
            outTween.Completed:Connect(function()
                if descendant.Parent then
                    returnTween:Play()
                end
            end)
        end
    end
end

local function spawnBurst(position: Vector3, color: Color3, size: number, duration: number)
    local part = Instance.new('Part')
    part.Name = 'Burst'
    part.Shape = Enum.PartType.Ball
    part.Size = Vector3.new(size, size, size)
    part.Material = Enum.Material.Neon
    part.Color = color
    part.Anchored = true
    part.CanCollide = false
    part.CanQuery = false
    part.CanTouch = false
    part.Transparency = 0.15
    part.CFrame = CFrame.new(position)
    part.Parent = getFxFolder()

    local tween = TweenService:Create(
        part,
        TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        {
            Size = Vector3.new(size * 2.4, size * 2.4, size * 2.4),
            Transparency = 1,
        }
    )
    tween:Play()
    Debris:AddItem(part, duration + 0.05)
end

local function spawnSlashArc(model: Model?, color: Color3)
    local root = getRootPart(model)
    if not root then
        return
    end

    local slash = Instance.new('Part')
    slash.Name = 'SlashArc'
    slash.Size = Vector3.new(0.25, 4.5, 7)
    slash.Material = Enum.Material.Neon
    slash.Color = color
    slash.Anchored = true
    slash.CanCollide = false
    slash.CanQuery = false
    slash.CanTouch = false
    slash.Transparency = 0.2
    slash.CFrame = root.CFrame
        * CFrame.new(0, 1.3, -2.6)
        * CFrame.Angles(math.rad(18), 0, math.rad(92))
    slash.Parent = getFxFolder()

    local tween = TweenService:Create(
        slash,
        TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        {
            CFrame = slash.CFrame * CFrame.Angles(0, math.rad(30), 0) * CFrame.new(0, 0, -1.2),
            Transparency = 1,
        }
    )
    tween:Play()
    Debris:AddItem(slash, 0.22)
end

local function spawnDodgeRing(model: Model?, color: Color3)
    local root = getRootPart(model)
    if not root then
        return
    end

    local ring = Instance.new('Part')
    ring.Name = 'DodgeRing'
    ring.Shape = Enum.PartType.Cylinder
    ring.Size = Vector3.new(0.15, 3.6, 3.6)
    ring.Material = Enum.Material.Neon
    ring.Color = color
    ring.Anchored = true
    ring.CanCollide = false
    ring.CanQuery = false
    ring.CanTouch = false
    ring.Transparency = 0.25
    ring.CFrame = root.CFrame * CFrame.new(0, -2.5, 0) * CFrame.Angles(0, 0, math.rad(90))
    ring.Parent = getFxFolder()

    local tween = TweenService:Create(
        ring,
        TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        {
            Size = Vector3.new(0.15, 6.4, 6.4),
            Transparency = 1,
        }
    )
    tween:Play()
    Debris:AddItem(ring, 0.25)
end

local function spawnFloatingLabel(model: Model?, text: string, color: Color3)
    local root = getRootPart(model)
    if not root then
        return
    end

    local anchor = Instance.new('Part')
    anchor.Name = 'CombatLabelAnchor'
    anchor.Size = Vector3.new(0.2, 0.2, 0.2)
    anchor.Transparency = 1
    anchor.Anchored = true
    anchor.CanCollide = false
    anchor.CanQuery = false
    anchor.CanTouch = false
    anchor.CFrame = root.CFrame * CFrame.new(0, 4.5, 0)
    anchor.Parent = getFxFolder()

    local billboard = Instance.new('BillboardGui')
    billboard.Size = UDim2.fromOffset(160, 42)
    billboard.AlwaysOnTop = true
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 0.5, 0)
    billboard.Adornee = anchor
    billboard.Parent = anchor

    local label = Instance.new('TextLabel')
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextColor3 = color
    label.TextStrokeTransparency = 0.2
    label.TextScaled = true
    label.Font = Enum.Font.GothamBold
    label.Parent = billboard

    local tween = TweenService:Create(
        anchor,
        TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        {
            CFrame = anchor.CFrame * CFrame.new(0, 1.4, 0),
        }
    )
    tween:Play()

    task.delay(0.38, function()
        if label.Parent then
            TweenService:Create(
                label,
                TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                { TextTransparency = 1, TextStrokeTransparency = 1 }
            ):Play()
        end
    end)

    Debris:AddItem(anchor, 0.55)
end

local function isLocalCharacter(characterId: string?): boolean
    local character = localPlayer.Character
    return characterId ~= nil and character ~= nil and character.Name == characterId
end

local function handleCombatTrace(payload)
    if payload.eventType == 'attack_started' or payload.eventType == 'queued_move_started' then
        spawnSlashArc(getCharacterModel(payload.sourceId), Color3.fromRGB(176, 236, 255))
        if isLocalCharacter(payload.sourceId) then
            pulseCamera(1.4, 0.12)
        end
        return
    end

    if payload.eventType == 'feint_accepted' then
        spawnBurst(
            getRootPart(getCharacterModel(payload.sourceId))
                    and getRootPart(getCharacterModel(payload.sourceId)).Position
                or Vector3.zero,
            Color3.fromRGB(214, 214, 214),
            0.7,
            0.18
        )
        return
    end

    if payload.eventType ~= 'combat_resolved' then
        return
    end

    local sourceModel = getCharacterModel(payload.sourceId)
    local targetModel = getCharacterModel(payload.targetId)
    local targetRoot = getRootPart(targetModel)
    local outcome = payload.resolverOutcome or 'none'

    if targetRoot then
        if outcome == 'hit_taken' or outcome == 'stagger' or outcome == 'guard_break' then
            spawnBurst(targetRoot.Position, Color3.fromRGB(255, 109, 109), 0.9, 0.2)
            flashCharacter(targetModel, Color3.fromRGB(255, 82, 82), 0.18)
            joltCharacter(targetModel, sourceModel, outcome == 'guard_break' and 0.75 or 0.45, 0.14)
            spawnFloatingLabel(targetModel, string.upper(outcome), Color3.fromRGB(255, 229, 160))
        elseif outcome == 'perfect_parry' or outcome == 'parry' then
            spawnBurst(targetRoot.Position, Color3.fromRGB(120, 200, 255), 1.05, 0.22)
            flashCharacter(targetModel, Color3.fromRGB(90, 190, 255), 0.18)
            flashCharacter(sourceModel, Color3.fromRGB(255, 220, 110), 0.14)
            joltCharacter(sourceModel, targetModel, 0.35, 0.12)
            spawnFloatingLabel(targetModel, string.upper(outcome), Color3.fromRGB(180, 240, 255))
        elseif outcome == 'clean_evade' then
            spawnBurst(targetRoot.Position, Color3.fromRGB(180, 255, 240), 0.75, 0.16)
            flashCharacter(targetModel, Color3.fromRGB(120, 255, 220), 0.14)
            spawnFloatingLabel(targetModel, 'EVADE', Color3.fromRGB(185, 255, 241))
        elseif outcome == 'block' then
            spawnBurst(targetRoot.Position, Color3.fromRGB(255, 191, 102), 0.8, 0.16)
            flashCharacter(targetModel, Color3.fromRGB(255, 196, 120), 0.12)
            joltCharacter(targetModel, sourceModel, 0.18, 0.1)
            spawnFloatingLabel(targetModel, 'BLOCK', Color3.fromRGB(255, 225, 155))
        end
    end

    if isLocalCharacter(payload.sourceId) or isLocalCharacter(payload.targetId) then
        pulseCamera(
            outcome == 'perfect_parry' and 2.4 or (outcome == 'guard_break' and 2.1 or 1.3),
            0.14
        )
    end
end

local function handleCombatResult(result)
    local localCharacter = localPlayer.Character
    if not localCharacter then
        return
    end

    local localModel = localCharacter

    if result.outcome == 'parry_started' then
        spawnBurst(
            getRootPart(localModel) and getRootPart(localModel).Position or Vector3.zero,
            Color3.fromRGB(120, 210, 255),
            0.85,
            0.18
        )
        flashCharacter(localModel, Color3.fromRGB(120, 210, 255), 0.16)
    elseif result.outcome == 'cancel_dodged' or result.outcome == 'dodge_started' then
        spawnDodgeRing(localModel, Color3.fromRGB(164, 255, 240))
    elseif result.outcome == 'feint_accepted' then
        spawnBurst(
            getRootPart(localModel) and getRootPart(localModel).Position or Vector3.zero,
            Color3.fromRGB(210, 210, 210),
            0.7,
            0.14
        )
    elseif result.accepted == false then
        flashCharacter(localModel, Color3.fromRGB(255, 120, 120), 0.09)
    end
end

local function handleLocomotionUpdate(update)
    if update.dodgeState ~= lastDodgeState then
        if update.dodgeState == 'startup' or update.dodgeState == 'iframe' then
            spawnDodgeRing(localPlayer.Character, Color3.fromRGB(170, 255, 240))
        end
        lastDodgeState = update.dodgeState
    end
end

function ProceduralCombatPresentation.init()
    if initialized then
        return
    end
    initialized = true

    RemoteRegistry.getRemoteEvent('COMBAT_TRACE').OnClientEvent:Connect(handleCombatTrace)
    RemoteRegistry.getRemoteEvent('COMBAT_RESULT').OnClientEvent:Connect(handleCombatResult)
    RemoteRegistry.getRemoteEvent('LOCOMOTION_UPDATE').OnClientEvent:Connect(handleLocomotionUpdate)
end

return ProceduralCombatPresentation
