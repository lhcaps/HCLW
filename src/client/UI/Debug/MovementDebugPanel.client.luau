--[[
    MovementDebugPanel - Client-side debug UI for movement state.
    Shows: current locomotion state, stamina bar, dodge state, cooldown, input status.
    Toggle with G key (placeholder).
]]

local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local TweenService = game:GetService('TweenService')

local MovementController = require(script.Parent.Parent.Parent.Controllers.MovementController)

local MovementDebugPanel = {}

local PANEL_NAME = 'MovementDebugPanel'
local UI_FOLDER_NAME = 'HCLW_DebugUI'

local localPlayer = Players.LocalPlayer
local panel: ScreenGui?
local staminaBar: Frame?
local stateLabel: TextLabel?
local staminaLabel: TextLabel?
local dodgeLabel: TextLabel?
local cooldownLabel: TextLabel?
local inputLabel: TextLabel?

local UPDATE_INTERVAL = 0.05
local lastUpdate = 0

function MovementDebugPanel.init()
    -- Build UI if not exists
    if not panel then
        MovementDebugPanel.buildUI()
    end

    -- Start update loop
    MovementDebugPanel.startUpdateLoop()

    print('[MovementDebugPanel] Initialized')
end

function MovementDebugPanel.buildUI()
    -- Find or create ScreenGui
    local debugFolder = localPlayer:FindFirstChild('PlayerGui')
    if not debugFolder then
        return
    end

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
    panelFrame.Size = UDim2.new(0, 280, 0, 200)
    panelFrame.Position = UDim2.new(0, 20, 0, 20)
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
    title.Position = UDim2.new(0, 12, 0, 8)
    title.Parent = panelFrame

    -- State display
    stateLabel = Instance.new('TextLabel')
    stateLabel.Size = UDim2.new(1, -24, 0, 20)
    stateLabel.Position = UDim2.new(0, 12, 0, 34)
    stateLabel.BackgroundTransparency = 1
    stateLabel.Text = 'state: idle'
    stateLabel.TextColor3 = Color3.fromHex('#a0e8ff')
    stateLabel.TextSize = 13
    stateLabel.Font = Enum.Font.GothamSemibold
    stateLabel.TextXAlignment = Enum.TextXAlignment.Left
    stateLabel.Parent = panelFrame

    -- Stamina bar background
    local staminaBarBg = Instance.new('Frame')
    staminaBarBg.Name = 'StaminaBarBg'
    staminaBarBg.Size = UDim2.new(1, -24, 0, 14)
    staminaBarBg.Position = UDim2.new(0, 12, 0, 58)
    staminaBarBg.BackgroundColor3 = Color3.fromHex('#1a1a25')
    staminaBarBg.BorderSizePixel = 0
    staminaBarBg.Parent = panelFrame

    local bgCorner = Instance.new('UICorner')
    bgCorner.CornerRadius = UDim.new(0, 4)
    bgCorner.Parent = staminaBarBg

    -- Stamina bar fill
    staminaBar = Instance.new('Frame')
    staminaBar.Name = 'StaminaFill'
    staminaBar.Size = UDim2.new(1, 0, 1, 0)
    staminaBar.BackgroundColor3 = Color3.fromHex('#00c896')
    staminaBar.BorderSizePixel = 0
    staminaBar.Parent = staminaBarBg

    local fillCorner = Instance.new('UICorner')
    fillCorner.CornerRadius = UDim.new(0, 4)
    fillCorner.Parent = staminaBar

    -- Stamina label
    staminaLabel = Instance.new('TextLabel')
    staminaLabel.Size = UDim2.new(1, -24, 0, 18)
    staminaLabel.Position = UDim2.new(0, 12, 0, 76)
    staminaLabel.BackgroundTransparency = 1
    staminaLabel.Text = 'stamina: 100 / 100'
    staminaLabel.TextColor3 = Color3.fromHex('#e8e8f0')
    staminaLabel.TextSize = 12
    staminaLabel.Font = Enum.Font.Gotham
    staminaLabel.TextXAlignment = Enum.TextXAlignment.Left
    staminaLabel.Parent = panelFrame

    -- Dodge state
    dodgeLabel = Instance.new('TextLabel')
    dodgeLabel.Size = UDim2.new(1, -24, 0, 18)
    dodgeLabel.Position = UDim2.new(0, 12, 0, 98)
    dodgeLabel.BackgroundTransparency = 1
    dodgeLabel.Text = 'dodge: idle'
    dodgeLabel.TextColor3 = Color3.fromHex('#ffb347')
    dodgeLabel.TextSize = 12
    dodgeLabel.Font = Enum.Font.Gotham
    dodgeLabel.TextXAlignment = Enum.TextXAlignment.Left
    dodgeLabel.Parent = panelFrame

    -- Cooldown
    cooldownLabel = Instance.new('TextLabel')
    cooldownLabel.Size = UDim2.new(1, -24, 0, 18)
    cooldownLabel.Position = UDim2.new(0, 12, 0, 118)
    cooldownLabel.BackgroundTransparency = 1
    cooldownLabel.Text = 'cooldown: 0.00s'
    cooldownLabel.TextColor3 = Color3.fromHex('#e8e8f0')
    cooldownLabel.TextSize = 12
    cooldownLabel.Font = Enum.Font.Gotham
    cooldownLabel.TextXAlignment = Enum.TextXAlignment.Left
    cooldownLabel.Parent = panelFrame

    -- Input status
    inputLabel = Instance.new('TextLabel')
    inputLabel.Size = UDim2.new(1, -24, 0, 18)
    inputLabel.Position = UDim2.new(0, 12, 0, 138)
    inputLabel.BackgroundTransparency = 1
    inputLabel.Text = 'sprint: off | strafe: off'
    inputLabel.TextColor3 = Color3.fromHex('#c8c8d8')
    inputLabel.TextSize = 12
    inputLabel.Font = Enum.Font.Gotham
    inputLabel.TextXAlignment = Enum.TextXAlignment.Left
    inputLabel.Parent = panelFrame

    -- Separator
    local sep = Instance.new('Frame')
    sep.Size = UDim2.new(1, -24, 0, 1)
    sep.Position = UDim2.new(0, 12, 0, 162)
    sep.BackgroundColor3 = Color3.fromHex('#2a2a35')
    sep.BorderSizePixel = 0
    sep.Parent = panelFrame

    -- Hint
    local hint = Instance.new('TextLabel')
    hint.Size = UDim2.new(1, -24, 0, 18)
    hint.Position = UDim2.new(0, 12, 0, 168)
    hint.BackgroundTransparency = 1
    hint.Text = '[G] toggle panel'
    hint.TextColor3 = Color3.fromHex('#555568')
    hint.TextSize = 11
    hint.Font = Enum.Font.Gotham
    hint.TextXAlignment = Enum.TextXAlignment.Left
    hint.Parent = panelFrame

    panel = uiContainer
end

function MovementDebugPanel.startUpdateLoop()
    RunService.RenderStepped:Connect(function()
        local now = os.clock()
        if now - lastUpdate < UPDATE_INTERVAL then
            return
        end
        lastUpdate = now
        MovementDebugPanel.refresh()
    end)
end

function MovementDebugPanel.refresh()
    if not panel then
        return
    end

    local debug = MovementController.getDebugInfo()
    if not debug then
        return
    end

    -- State
    if stateLabel then
        stateLabel.Text = `state: {debug.state}`
        -- Color by state
        if debug.state == 'sprint' then
            stateLabel.TextColor3 = Color3.fromHex('#00ff88')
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
        local fill = math.clamp(debug.staminaPercent, 0, 1)
        staminaBar.Size = UDim2.new(fill, 0, 1, 0)
        -- Color: green when full, yellow when low, red when critical
        if debug.staminaPercent > 0.5 then
            staminaBar.BackgroundColor3 = Color3.fromHex('#00c896')
        elseif debug.staminaPercent > 0.2 then
            staminaBar.BackgroundColor3 = Color3.fromHex('#e8c800')
        else
            staminaBar.BackgroundColor3 = Color3.fromHex('#e85050')
        end
    end

    -- Stamina label
    if staminaLabel then
        staminaLabel.Text = `stamina: {math.floor(debug.stamina)} / {debug.maxStamina}`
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
        cooldownLabel.Text = `cooldown: {string.format('%.2f', debug.cooldownRemaining)}s`
    end

    -- Input status
    if inputLabel then
        local sprintStr = if debug.isSprinting then 'on' else 'off'
        local strafeStr = if debug.isStrafeLocked then 'on' else 'off'
        inputLabel.Text = `sprint: {sprintStr} | strafe: {strafeStr}`
    end
end

function MovementDebugPanel.setVisible(visible: boolean)
    if panel then
        panel.Enabled = visible
    end
end

function MovementDebugPanel.isVisible(): boolean
    return panel and panel.Enabled or false
end

return MovementDebugPanel
