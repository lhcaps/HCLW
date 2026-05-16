local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local UserInputService = game:GetService('UserInputService')
local Workspace = game:GetService('Workspace')

local InputConfig = require(script.Parent.Parent.Parent.Parent.Shared.Config.InputConfig)
local RemoteRegistry = require(script.Parent.Parent.Parent.Parent.Shared.Net.RemoteRegistry)
local CombatController = require(script.Parent.Parent.Parent.Controllers.CombatControllerShared)
local MovementController = require(script.Parent.Parent.Parent.Controllers.MovementController)
local DebugInputTracker = require(script.Parent.Parent.Parent.Input.DebugInputTracker)

local StudioDevPanel = {}

type TabKey = 'scenes' | 'statistics'

local localPlayer = Players.LocalPlayer
local panelFrame: Frame?
local statusLabel: TextLabel?
local toggleButton: TextButton?
local statsLabel: TextLabel?
local panelVisible = true
local initialized = false
local activeTab: TabKey = 'scenes'
local tabButtons: { [string]: TextButton } = {}
local tabFrames: { [string]: Frame } = {}
local lastStatsUpdate = 0
local STATS_UPDATE_INTERVAL = 0.08

local function setStatus(text: string, color: Color3?)
    if statusLabel then
        statusLabel.Text = text
        statusLabel.TextColor3 = color or Color3.fromRGB(151, 182, 214)
    end
end

local function fireCommand(action: string, sceneType: string?, dummyType: string?)
    setStatus('status: sending command...', Color3.fromRGB(173, 232, 255))
    RemoteRegistry.getRemoteEvent('DEV_SCENE_COMMAND'):FireServer({
        action = action,
        sceneType = sceneType,
        dummyType = dummyType,
    })
end

local function formatBool(flag: boolean?): string
    return if flag then 'on' else 'off'
end

local function formatNumber(value: number?): string
    return string.format('%.1f', value or 0)
end

local function formatPercent(value: number?): string
    return string.format('%d%%', math.floor(math.clamp(value or 0, 0, 1) * 100 + 0.5))
end

local function findModelByName(name: string?): Model?
    if type(name) ~= 'string' or name == '' then
        return nil
    end

    local found = Workspace:FindFirstChild(name, true)
    if found and found:IsA('Model') then
        return found
    end

    return nil
end

local function getTrackedTargetInfo(targetId: string?): string
    local model = findModelByName(targetId)
    if not model then
        return 'none'
    end

    local behavior = model:GetAttribute('HCLWDummyBehavior')
    local dummyState = model:GetAttribute('HCLWDummyState')
    local dummyPhase = model:GetAttribute('HCLWDummyCombatPhase')
    local dummyDodge = model:GetAttribute('HCLWDummyDodgeState')
    local bodyState = model:GetAttribute('HCLWBodyState')

    if type(behavior) == 'string' then
        return string.format(
            '%s | %s | phase %s | dodge %s',
            behavior,
            tostring(dummyState or 'idle'),
            tostring(dummyPhase or 'neutral'),
            tostring(dummyDodge or 'idle')
        )
    end

    if type(bodyState) == 'string' then
        return string.format('body %s', bodyState)
    end

    return model.Name
end

local function buildStatsText(): string
    local movementDebug = MovementController.getDebugInfo()
    local combatDebug = CombatController.getDebugInfo()
    local inputDebug = DebugInputTracker.getSnapshot()
    local character = localPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass('Humanoid')
    local root = character and character:FindFirstChild('HumanoidRootPart')
    local combatTarget = CombatController.getNearestCombatTarget()
    local interactTarget = CombatController.getNearestInteractable()
    local bodyTarget = CombatController.getNearestBodyTarget()
    local characterName = character and character.Name or 'none'
    local health = humanoid and humanoid.Health or 0
    local maxHealth = humanoid and humanoid.MaxHealth or 0
    local worldSpeed = root and Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
        or 0

    return table.concat({
        string.format('character: %s', characterName),
        string.format(
            'state: %s | dodge: %s | phase: %s',
            tostring(movementDebug.state),
            tostring(movementDebug.dodgeState),
            tostring(combatDebug.currentPhase)
        ),
        string.format(
            'health: %d/%d | stamina: %d/%d (%s) | tempo: %d/%d (%s)',
            math.floor(health + 0.5),
            math.floor(maxHealth + 0.5),
            math.floor(movementDebug.stamina + 0.5),
            math.floor(movementDebug.maxStamina + 0.5),
            formatPercent(movementDebug.staminaPercent),
            math.floor(movementDebug.tempo + 0.5),
            math.floor(movementDebug.maxTempo + 0.5),
            formatPercent(movementDebug.tempoPercent)
        ),
        string.format(
            'grounded: %s | sprint: %s | crouch: %s | shift lock: %s',
            formatBool(movementDebug.isGrounded == true),
            formatBool(movementDebug.isSprinting),
            formatBool(movementDebug.isCrouching),
            formatBool(movementDebug.shiftLockEnabled)
        ),
        string.format(
            'speed: %s local / %s world | vertical: %s | tagged: %s',
            formatNumber(movementDebug.horizontalSpeed),
            formatNumber(worldSpeed),
            formatNumber(movementDebug.verticalSpeed),
            formatBool(movementDebug.isCombatTagged)
        ),
        string.format(
            'move dir: x=%s z=%s | cooldown: %ss',
            formatNumber(movementDebug.moveDirection.X),
            formatNumber(movementDebug.moveDirection.Z),
            formatNumber(movementDebug.cooldownRemaining)
        ),
        string.format(
            'combat: %s | move: %s | attack: %s | combo: %s | pending: %s',
            tostring(combatDebug.currentWeapon),
            tostring(combatDebug.moveId or 'none'),
            tostring(combatDebug.attackType),
            tostring(combatDebug.comboStep),
            tostring(combatDebug.pendingInputs)
        ),
        string.format(
            'input: action %s | held %s',
            tostring(inputDebug.action),
            tostring(inputDebug.held)
        ),
        string.format('input chain: %s', tostring(inputDebug.chain)),
        string.format(
            'targets: combat %s | interact %s | body %s',
            tostring(combatTarget or 'none'),
            tostring(interactTarget or 'none'),
            tostring(bodyTarget or 'none')
        ),
        string.format(
            'target detail: %s',
            getTrackedTargetInfo(combatTarget or interactTarget or bodyTarget)
        ),
        string.format(
            'traversal: %s | last reject: %s',
            tostring(movementDebug.traversalReason or 'free'),
            tostring(movementDebug.lastRejectedReason or 'none')
        ),
    }, '\n')
end

local function refreshStats()
    if not panelVisible or activeTab ~= 'statistics' or not statsLabel then
        return
    end

    local now = os.clock()
    if now - lastStatsUpdate < STATS_UPDATE_INTERVAL then
        return
    end
    lastStatsUpdate = now

    statsLabel.Text = buildStatsText()
end

local function makeTabButton(
    parent: Instance,
    label: string,
    position: UDim2,
    callback: () -> ()
): TextButton
    local button = Instance.new('TextButton')
    button.Size = UDim2.fromOffset(128, 28)
    button.Position = position
    button.BackgroundColor3 = Color3.fromRGB(26, 31, 40)
    button.BorderSizePixel = 0
    button.Text = label
    button.TextColor3 = Color3.fromRGB(205, 227, 255)
    button.TextSize = 11
    button.Font = Enum.Font.GothamBold
    button.Parent = parent

    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 6)
    corner.Parent = button

    button.MouseButton1Click:Connect(callback)
    return button
end

local function makeGridButton(
    parent: Instance,
    text: string,
    index: number,
    callback: () -> ()
)
    local column = (index - 1) % 2
    local row = math.floor((index - 1) / 2)

    local button = Instance.new('TextButton')
    button.Name = text:gsub('%s+', '')
    button.Size = UDim2.new(0.5, -10, 0, 30)
    button.Position = UDim2.fromOffset(column * 150, row * 36)
    button.BackgroundColor3 = Color3.fromRGB(29, 34, 42)
    button.BorderSizePixel = 0
    button.Text = text
    button.TextColor3 = Color3.fromRGB(235, 242, 255)
    button.TextSize = 11
    button.Font = Enum.Font.GothamBold
    button.Parent = parent

    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 5)
    corner.Parent = button

    button.MouseButton1Click:Connect(callback)
    return button
end

local function setActiveTab(tabKey: TabKey)
    activeTab = tabKey

    for key, frame in pairs(tabFrames) do
        frame.Visible = key == tabKey
    end

    for key, button in pairs(tabButtons) do
        local isActive = key == tabKey
        button.BackgroundColor3 = if isActive
            then Color3.fromRGB(52, 84, 120)
            else Color3.fromRGB(26, 31, 40)
        button.TextColor3 = if isActive
            then Color3.fromRGB(240, 247, 255)
            else Color3.fromRGB(205, 227, 255)
    end

    refreshStats()
end

local function buildPanel()
    local playerGui = localPlayer:WaitForChild('PlayerGui')

    local existing = playerGui:FindFirstChild('HCLW_StudioDevPanel')
    if existing then
        existing:Destroy()
    end

    local gui = Instance.new('ScreenGui')
    gui.Name = 'HCLW_StudioDevPanel'
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 20
    gui.Parent = playerGui

    local frame = Instance.new('Frame')
    frame.Name = 'Panel'
    frame.Size = UDim2.fromOffset(324, 540)
    frame.Position = UDim2.new(1, -344, 0, 20)
    frame.BackgroundColor3 = Color3.fromRGB(11, 13, 18)
    frame.BackgroundTransparency = 0.12
    frame.BorderSizePixel = 0
    frame.Parent = gui

    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 10)
    corner.Parent = frame

    local stroke = Instance.new('UIStroke')
    stroke.Color = Color3.fromRGB(67, 92, 120)
    stroke.Thickness = 1
    stroke.Parent = frame

    local title = Instance.new('TextLabel')
    title.Size = UDim2.new(1, -20, 0, 24)
    title.Position = UDim2.fromOffset(10, 7)
    title.BackgroundTransparency = 1
    title.Text = 'HCLW Studio Playtest'
    title.TextColor3 = Color3.fromRGB(173, 232, 255)
    title.TextSize = 13
    title.Font = Enum.Font.GothamBold
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = frame

    local tabBar = Instance.new('Frame')
    tabBar.Name = 'Tabs'
    tabBar.Size = UDim2.new(1, -20, 0, 32)
    tabBar.Position = UDim2.fromOffset(10, 36)
    tabBar.BackgroundTransparency = 1
    tabBar.Parent = frame

    local contentFrame = Instance.new('Frame')
    contentFrame.Name = 'Content'
    contentFrame.Size = UDim2.new(1, -20, 0, 412)
    contentFrame.Position = UDim2.fromOffset(10, 76)
    contentFrame.BackgroundColor3 = Color3.fromRGB(15, 19, 25)
    contentFrame.BorderSizePixel = 0
    contentFrame.Parent = frame

    local contentCorner = Instance.new('UICorner')
    contentCorner.CornerRadius = UDim.new(0, 8)
    contentCorner.Parent = contentFrame

    local contentStroke = Instance.new('UIStroke')
    contentStroke.Color = Color3.fromRGB(40, 53, 70)
    contentStroke.Thickness = 1
    contentStroke.Parent = contentFrame

    local scenesFrame = Instance.new('Frame')
    scenesFrame.Name = 'Scenes'
    scenesFrame.Size = UDim2.new(1, -16, 1, -16)
    scenesFrame.Position = UDim2.fromOffset(8, 8)
    scenesFrame.BackgroundTransparency = 1
    scenesFrame.Parent = contentFrame
    tabFrames.scenes = scenesFrame

    local statisticsFrame = Instance.new('Frame')
    statisticsFrame.Name = 'Statistics'
    statisticsFrame.Size = UDim2.new(1, -16, 1, -16)
    statisticsFrame.Position = UDim2.fromOffset(8, 8)
    statisticsFrame.BackgroundTransparency = 1
    statisticsFrame.Parent = contentFrame
    tabFrames.statistics = statisticsFrame

    tabButtons.scenes = makeTabButton(tabBar, 'Playtest Tools', UDim2.fromOffset(0, 0), function()
        setActiveTab('scenes')
    end)
    tabButtons.statistics = makeTabButton(tabBar, 'User Statistics', UDim2.fromOffset(136, 0), function()
        setActiveTab('statistics')
    end)

    local sceneButtons = {
        {
            label = 'Spawn Test Scene',
            callback = function()
                fireCommand('spawn_scene', 'test')
            end,
        },
        {
            label = 'Spawn Combat Room',
            callback = function()
                fireCommand('spawn_scene', 'combat')
            end,
        },
        {
            label = 'Spawn Boss Room',
            callback = function()
                fireCommand('spawn_scene', 'boss')
            end,
        },
        {
            label = 'Run Studio Harness',
            callback = function()
                fireCommand('run_harness', nil)
            end,
        },
        {
            label = 'Clear Playtest Scene',
            callback = function()
                fireCommand('clear_scene', nil)
            end,
        },
        {
            label = 'Spawn Neutral Dummy',
            callback = function()
                fireCommand('spawn_dummy', nil, 'neutral')
            end,
        },
        {
            label = 'Spawn Attack Dummy',
            callback = function()
                fireCommand('spawn_dummy', nil, 'attack')
            end,
        },
        {
            label = 'Spawn Parry Dummy',
            callback = function()
                fireCommand('spawn_dummy', nil, 'auto_parry')
            end,
        },
        {
            label = 'Spawn Block Dummy',
            callback = function()
                fireCommand('spawn_dummy', nil, 'auto_block')
            end,
        },
        {
            label = 'Spawn Dodge Dummy',
            callback = function()
                fireCommand('spawn_dummy', nil, 'auto_dodge')
            end,
        },
        {
            label = 'Spawn Mixed Dummy',
            callback = function()
                fireCommand('spawn_dummy', nil, 'mixed')
            end,
        },
        {
            label = 'Spawn Knocked Dummy',
            callback = function()
                fireCommand('spawn_dummy', nil, 'knocked')
            end,
        },
    }

    for index, buttonData in ipairs(sceneButtons) do
        makeGridButton(scenesFrame, buttonData.label, index, buttonData.callback)
    end

    local sceneHint = Instance.new('TextLabel')
    sceneHint.Size = UDim2.new(1, 0, 0, 48)
    sceneHint.Position = UDim2.new(0, 0, 1, -52)
    sceneHint.BackgroundTransparency = 1
    sceneHint.Text = 'Spawn tools stay on this tab.\nStatistic tab tracks your live movement/combat/input state and the dummy you are facing.'
    sceneHint.TextColor3 = Color3.fromRGB(120, 136, 160)
    sceneHint.TextSize = 11
    sceneHint.Font = Enum.Font.Gotham
    sceneHint.TextWrapped = true
    sceneHint.TextXAlignment = Enum.TextXAlignment.Left
    sceneHint.TextYAlignment = Enum.TextYAlignment.Bottom
    sceneHint.Parent = scenesFrame

    local statsHeader = Instance.new('TextLabel')
    statsHeader.Size = UDim2.new(1, 0, 0, 18)
    statsHeader.BackgroundTransparency = 1
    statsHeader.Text = 'Live local state, input chain, nearest target, and dummy telemetry'
    statsHeader.TextColor3 = Color3.fromRGB(151, 182, 214)
    statsHeader.TextSize = 11
    statsHeader.Font = Enum.Font.Gotham
    statsHeader.TextWrapped = true
    statsHeader.TextXAlignment = Enum.TextXAlignment.Left
    statsHeader.TextYAlignment = Enum.TextYAlignment.Top
    statsHeader.Parent = statisticsFrame

    local newStatsLabel = Instance.new('TextLabel')
    newStatsLabel.Size = UDim2.new(1, 0, 1, -26)
    newStatsLabel.Position = UDim2.fromOffset(0, 26)
    newStatsLabel.BackgroundTransparency = 1
    newStatsLabel.Text = 'collecting stats...'
    newStatsLabel.TextColor3 = Color3.fromRGB(235, 242, 255)
    newStatsLabel.TextSize = 12
    newStatsLabel.Font = Enum.Font.Code
    newStatsLabel.TextWrapped = true
    newStatsLabel.TextXAlignment = Enum.TextXAlignment.Left
    newStatsLabel.TextYAlignment = Enum.TextYAlignment.Top
    newStatsLabel.Parent = statisticsFrame
    statsLabel = newStatsLabel

    local newStatusLabel = Instance.new('TextLabel')
    newStatusLabel.Size = UDim2.new(1, -20, 0, 28)
    newStatusLabel.Position = UDim2.fromOffset(10, 492)
    newStatusLabel.BackgroundTransparency = 1
    newStatusLabel.Text = 'status: ready'
    newStatusLabel.TextColor3 = Color3.fromRGB(151, 182, 214)
    newStatusLabel.TextSize = 11
    newStatusLabel.Font = Enum.Font.Gotham
    newStatusLabel.TextWrapped = true
    newStatusLabel.TextXAlignment = Enum.TextXAlignment.Left
    newStatusLabel.TextYAlignment = Enum.TextYAlignment.Top
    newStatusLabel.Parent = frame
    statusLabel = newStatusLabel

    local hint = Instance.new('TextLabel')
    hint.Size = UDim2.new(1, -20, 0, 18)
    hint.Position = UDim2.fromOffset(10, 518)
    hint.BackgroundTransparency = 1
    hint.Text = '[F8] panel | [F7] combat HUD | [F6] movement | [Alt] shift lock'
    hint.TextColor3 = Color3.fromRGB(110, 125, 145)
    hint.TextSize = 11
    hint.Font = Enum.Font.Gotham
    hint.TextXAlignment = Enum.TextXAlignment.Left
    hint.Parent = frame

    panelFrame = frame

    local newToggleButton = Instance.new('TextButton')
    newToggleButton.Name = 'StudioPanelToggle'
    newToggleButton.Size = UDim2.fromOffset(42, 24)
    newToggleButton.Position = UDim2.new(1, -54, 0, 20)
    newToggleButton.BackgroundColor3 = Color3.fromRGB(22, 27, 35)
    newToggleButton.BorderSizePixel = 0
    newToggleButton.Text = 'DEV'
    newToggleButton.TextColor3 = Color3.fromRGB(173, 232, 255)
    newToggleButton.TextSize = 11
    newToggleButton.Font = Enum.Font.GothamBold
    newToggleButton.Parent = gui
    newToggleButton.MouseButton1Click:Connect(function()
        StudioDevPanel.setVisible(not panelVisible)
    end)
    toggleButton = newToggleButton

    setActiveTab('scenes')
end

function StudioDevPanel.setVisible(visible: boolean)
    panelVisible = visible
    if panelFrame then
        panelFrame.Visible = visible
    end
    if toggleButton then
        toggleButton.Visible = true
    end
end

function StudioDevPanel.init()
    if initialized then
        return
    end
    initialized = true

    buildPanel()
    StudioDevPanel.setVisible(true)
    setStatus('status: ready', Color3.fromRGB(151, 182, 214))

    RemoteRegistry.getRemoteEvent('DEV_SCENE_STATUS').OnClientEvent:Connect(function(payload)
        if type(payload) ~= 'table' then
            return
        end

        local ok = payload.ok == true
        local message = payload.message or 'no status'
        setStatus(
            string.format('status: %s', message),
            if ok then Color3.fromRGB(129, 225, 151) else Color3.fromRGB(255, 138, 138)
        )
    end)

    RunService.RenderStepped:Connect(refreshStats)

    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then
            return
        end

        if input.KeyCode == InputConfig.debug.studioPanel then
            StudioDevPanel.setVisible(not panelVisible)
        end
    end)
end

return StudioDevPanel
