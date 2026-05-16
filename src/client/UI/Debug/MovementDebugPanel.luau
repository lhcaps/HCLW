--[[
    MovementDebugPanel - Client-side debug UI for movement state.
    Shows: current locomotion state, stamina bar, dodge state, cooldown, input status.
    Toggle with G key (placeholder).
]]

local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local UserInputService = game:GetService('UserInputService')
local _TweenService = game:GetService('TweenService')

local InputConfig = require(script.Parent.Parent.Parent.Parent.Shared.Config.InputConfig)
local MovementController = require(script.Parent.Parent.Parent.Controllers.MovementController)

local MovementDebugPanel = {}

local PANEL_NAME = 'MovementDebugPanel'
local UI_FOLDER_NAME = 'HCLW_DebugUI'

local localPlayer = Players.LocalPlayer
local panel: ScreenGui?
local staminaBar: Frame?
local stateLabel: TextLabel?
local staminaLabel: TextLabel?
local tempoLabel: TextLabel?
local dodgeLabel: TextLabel?
local cooldownLabel: TextLabel?
local inputLabel: TextLabel?

local UPDATE_INTERVAL = 0.05
local lastUpdate = 0
local initialized = false
local panelVisible = false

function MovementDebugPanel.init()
    if initialized then
        return
    end
    initialized = true

    -- Build UI if not exists
    if not panel then
        MovementDebugPanel.buildUI()
    end

    MovementDebugPanel.setVisible(false)

    -- Start update loop
    MovementDebugPanel.startUpdateLoop()
    MovementDebugPanel.bindToggle()

    print('[MovementDebugPanel] Initialized')
end

function MovementDebugPanel.buildUI()
    -- Find or create ScreenGui
    local debugFolder = localPlayer:WaitForChild('PlayerGui')

    local existingGui = debugFolder:FindFirstChild(UI_FOLDER_NAME)
    if existingGui then
        existingGui:Destroy()
    end

    local uiContainer = Instance.new('ScreenGui')
    uiContainer.Name = UI_FOLDER_NAME
    uiContainer.ResetOnSpawn = false
    uiContainer.IgnoreGuiInset = true
    uiContainer.Parent = debugFolder

    -- Main panel frame
    local panelFrame = Instance.new('Frame')
    panelFrame.Name = PANEL_NAME
    panelFrame.Size = UDim2.fromOffset(280, 222)
    panelFrame.Position = UDim2.fromOffset(20, 20)
    panelFrame.BackgroundColor3 = Color3.fromHex('#0d0d12')
    panelFrame.BackgroundTransparency = 0.3
    panelFrame.BorderSizePixel = 0
    panelFrame.Parent = uiContainer

    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 6)
    corner.Parent = panelFrame

    local stroke = Instance.new('UIStroke')
    stroke.Color = Color3.fromHex('#3a3a50')
    stroke.Thickness = 1
    stroke.Parent = panelFrame

    -- Title
    local title = Instance.new('TextLabel')
    title.Size = UDim2.new(1, 0, 0, 22)
    title.BackgroundTransparency = 1
    title.Text = 'Movement Debug'
    title.TextColor3 = Color3.fromHex('#e8e8f0')
    title.TextSize = 14
    title.Font = Enum.Font.GothamBold
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Position = UDim2.fromOffset(12, 8)
    title.Parent = panelFrame

    -- State display
    local newStateLabel = Instance.new('TextLabel')
    newStateLabel.Size = UDim2.new(1, -24, 0, 20)
    newStateLabel.Position = UDim2.fromOffset(12, 34)
    newStateLabel.BackgroundTransparency = 1
    newStateLabel.Text = 'state: idle'
    newStateLabel.TextColor3 = Color3.fromHex('#a0e8ff')
    newStateLabel.TextSize = 13
    newStateLabel.Font = Enum.Font.GothamBold
    newStateLabel.TextXAlignment = Enum.TextXAlignment.Left
    newStateLabel.Parent = panelFrame
    stateLabel = newStateLabel

    -- Stamina bar background
    local staminaBarBg = Instance.new('Frame')
    staminaBarBg.Name = 'StaminaBarBg'
    staminaBarBg.Size = UDim2.new(1, -24, 0, 14)
    staminaBarBg.Position = UDim2.fromOffset(12, 58)
    staminaBarBg.BackgroundColor3 = Color3.fromHex('#1a1a25')
    staminaBarBg.BorderSizePixel = 0
    staminaBarBg.Parent = panelFrame

    local bgCorner = Instance.new('UICorner')
    bgCorner.CornerRadius = UDim.new(0, 4)
    bgCorner.Parent = staminaBarBg

    -- Stamina bar fill
    local newStaminaBar = Instance.new('Frame')
    newStaminaBar.Name = 'StaminaFill'
    newStaminaBar.Size = UDim2.fromScale(1, 1)
    newStaminaBar.BackgroundColor3 = Color3.fromHex('#00c896')
    newStaminaBar.BorderSizePixel = 0
    newStaminaBar.Parent = staminaBarBg
    staminaBar = newStaminaBar

    local fillCorner = Instance.new('UICorner')
    fillCorner.CornerRadius = UDim.new(0, 4)
    fillCorner.Parent = newStaminaBar

    -- Stamina label
    local newStaminaLabel = Instance.new('TextLabel')
    newStaminaLabel.Size = UDim2.new(1, -24, 0, 18)
    newStaminaLabel.Position = UDim2.fromOffset(12, 76)
    newStaminaLabel.BackgroundTransparency = 1
    newStaminaLabel.Text = 'stamina: 100 / 100'
    newStaminaLabel.TextColor3 = Color3.fromHex('#e8e8f0')
    newStaminaLabel.TextSize = 12
    newStaminaLabel.Font = Enum.Font.Gotham
    newStaminaLabel.TextXAlignment = Enum.TextXAlignment.Left
    newStaminaLabel.Parent = panelFrame
    staminaLabel = newStaminaLabel

    local newTempoLabel = Instance.new('TextLabel')
    newTempoLabel.Size = UDim2.new(1, -24, 0, 18)
    newTempoLabel.Position = UDim2.fromOffset(12, 96)
    newTempoLabel.BackgroundTransparency = 1
    newTempoLabel.Text = 'tempo: 0 / 100'
    newTempoLabel.TextColor3 = Color3.fromHex('#86d8ff')
    newTempoLabel.TextSize = 12
    newTempoLabel.Font = Enum.Font.Gotham
    newTempoLabel.TextXAlignment = Enum.TextXAlignment.Left
    newTempoLabel.Parent = panelFrame
    tempoLabel = newTempoLabel

    -- Dodge state
    local newDodgeLabel = Instance.new('TextLabel')
    newDodgeLabel.Size = UDim2.new(1, -24, 0, 18)
    newDodgeLabel.Position = UDim2.fromOffset(12, 118)
    newDodgeLabel.BackgroundTransparency = 1
    newDodgeLabel.Text = 'dodge: idle'
    newDodgeLabel.TextColor3 = Color3.fromHex('#ffb347')
    newDodgeLabel.TextSize = 12
    newDodgeLabel.Font = Enum.Font.Gotham
    newDodgeLabel.TextXAlignment = Enum.TextXAlignment.Left
    newDodgeLabel.Parent = panelFrame
    dodgeLabel = newDodgeLabel

    -- Cooldown
    local newCooldownLabel = Instance.new('TextLabel')
    newCooldownLabel.Size = UDim2.new(1, -24, 0, 18)
    newCooldownLabel.Position = UDim2.fromOffset(12, 138)
    newCooldownLabel.BackgroundTransparency = 1
    newCooldownLabel.Text = 'cooldown: 0.00s'
    newCooldownLabel.TextColor3 = Color3.fromHex('#e8e8f0')
    newCooldownLabel.TextSize = 12
    newCooldownLabel.Font = Enum.Font.Gotham
    newCooldownLabel.TextXAlignment = Enum.TextXAlignment.Left
    newCooldownLabel.Parent = panelFrame
    cooldownLabel = newCooldownLabel

    -- Input status
    local newInputLabel = Instance.new('TextLabel')
    newInputLabel.Size = UDim2.new(1, -24, 0, 18)
    newInputLabel.Position = UDim2.fromOffset(12, 158)
    newInputLabel.BackgroundTransparency = 1
    newInputLabel.Text = 'sprint: off | crouch: off | hidden: off'
    newInputLabel.TextColor3 = Color3.fromHex('#c8c8d8')
    newInputLabel.TextSize = 12
    newInputLabel.Font = Enum.Font.Gotham
    newInputLabel.TextXAlignment = Enum.TextXAlignment.Left
    newInputLabel.Parent = panelFrame
    inputLabel = newInputLabel

    -- Separator
    local sep = Instance.new('Frame')
    sep.Size = UDim2.new(1, -24, 0, 1)
    sep.Position = UDim2.fromOffset(12, 182)
    sep.BackgroundColor3 = Color3.fromHex('#2a2a35')
    sep.BorderSizePixel = 0
    sep.Parent = panelFrame

    -- Hint
    local hint = Instance.new('TextLabel')
    hint.Size = UDim2.new(1, -24, 0, 18)
    hint.Position = UDim2.fromOffset(12, 188)
    hint.BackgroundTransparency = 1
    hint.Text = '[F6] toggle panel'
    hint.TextColor3 = Color3.fromHex('#555568')
    hint.TextSize = 11
    hint.Font = Enum.Font.Gotham
    hint.TextXAlignment = Enum.TextXAlignment.Left
    hint.Parent = panelFrame

    panel = uiContainer
end

function MovementDebugPanel.startUpdateLoop()
    RunService.RenderStepped:Connect(function()
        if not panelVisible then
            return
        end
        local now = os.clock()
        if now - lastUpdate < UPDATE_INTERVAL then
            return
        end
        lastUpdate = now
        MovementDebugPanel.refresh()
    end)
end

function MovementDebugPanel.bindToggle()
    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then
            return
        end

        if input.KeyCode == InputConfig.debug.movementPanel then
            MovementDebugPanel.setVisible(not panelVisible)
        end
    end)
end

function MovementDebugPanel.refresh()
    if not panel or not panelVisible then
        return
    end

    local debug = MovementController.getDebugInfo()
    if not debug or debug.maxStamina <= 0 then
        return
    end

    local staminaPercent = math.clamp(debug.staminaPercent or 0, 0, 1)
    local tempo = debug.tempo or 0
    local maxTempo = math.max(1, debug.maxTempo or 100)
    local cooldownRemaining = debug.cooldownRemaining or 0

    -- State
    if stateLabel then
        stateLabel.Text = `state: {debug.state}`
        -- Color by state
        if debug.state == 'sprint' then
            stateLabel.TextColor3 = Color3.fromHex('#00ff88')
        elseif debug.state == 'airDash' then
            stateLabel.TextColor3 = Color3.fromHex('#5ec8ff')
        elseif debug.state == 'crouch' then
            stateLabel.TextColor3 = Color3.fromHex('#b8f28f')
        elseif debug.state == 'stunned' then
            stateLabel.TextColor3 = Color3.fromHex('#ff4444')
        elseif debug.state == 'dodgeIFrame' then
            stateLabel.TextColor3 = Color3.fromHex('#4488ff')
        else
            stateLabel.TextColor3 = Color3.fromHex('#a0e8ff')
        end
    end

    -- Stamina bar
    if staminaBar then
        staminaBar.Size = UDim2.fromScale(staminaPercent, 1)
        -- Color: green when full, yellow when low, red when critical
        if staminaPercent > 0.5 then
            staminaBar.BackgroundColor3 = Color3.fromHex('#00c896')
        elseif staminaPercent > 0.2 then
            staminaBar.BackgroundColor3 = Color3.fromHex('#e8c800')
        else
            staminaBar.BackgroundColor3 = Color3.fromHex('#e85050')
        end
    end

    -- Stamina label
    if staminaLabel then
        staminaLabel.Text = `stamina: {math.floor(debug.stamina)} / {debug.maxStamina}`
    end

    if tempoLabel then
        tempoLabel.Text = `tempo: {math.floor(tempo)} / {math.floor(maxTempo)}`
    end

    -- Dodge
    if dodgeLabel then
        dodgeLabel.Text = `dodge: {debug.dodgeState}`
        if debug.dodgeState == 'iframe' then
            dodgeLabel.TextColor3 = Color3.fromHex('#4488ff')
        elseif debug.dodgeState == 'recovery' then
            dodgeLabel.TextColor3 = Color3.fromHex('#ffb347')
        else
            dodgeLabel.TextColor3 = Color3.fromHex('#e8e8f0')
        end
    end

    -- Cooldown
    if cooldownLabel then
        cooldownLabel.Text = `cooldown: {string.format('%.2f', cooldownRemaining)}s`
    end

    -- Input status
    if inputLabel then
        local sprintStr = if debug.isSprinting then 'on' else 'off'
        local crouchStr = if debug.isCrouching then 'on' else 'off'
        local hiddenStr = if debug.isHidden then 'on' else 'off'
        inputLabel.Text = `sprint: {sprintStr} | crouch: {crouchStr} | hidden: {hiddenStr}`
    end
end

function MovementDebugPanel.setVisible(visible: boolean)
    panelVisible = visible
    if panel then
        panel.Enabled = visible
    end
end

function MovementDebugPanel.isVisible(): boolean
    return panelVisible
end

return MovementDebugPanel
