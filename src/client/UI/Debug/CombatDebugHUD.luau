--[[
    CombatDebugHUD - lightweight Studio/debug overlay for the active combat stack.
    Reads the authoritative combat/movement remotes that the playable path uses.
]]

local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local UserInputService = game:GetService('UserInputService')

local InputConfig = require(script.Parent.Parent.Parent.Parent.Shared.Config.InputConfig)
local RemoteRegistry = require(script.Parent.Parent.Parent.Parent.Shared.Net.RemoteRegistry)
local CombatController = require(script.Parent.Parent.Parent.Controllers.CombatControllerShared)
local MovementController = require(script.Parent.Parent.Parent.Controllers.MovementController)

local CombatDebugHUD = {}

local TOGGLE_KEY = InputConfig.debug.combatHud
local POSITION = UDim2.new(0.5, -200, 0, 10)
local SIZE = UDim2.fromOffset(400, 248)

local ScreenGui: ScreenGui? = nil
local MainFrame: Frame? = nil
local Labels: { [string]: TextLabel } = {}
local initialized = false
local localPlayer = Players.LocalPlayer

local latestCharacterStates: { [string]: { [string]: any } } = {}
local latestCombatResult: { [string]: any }? = nil
local latestCombatTrace: { [string]: any }? = nil

local LABEL_DEFS: { { key: string, label: string, color: Color3 } } = {
    { key = 'combatPhase', label = 'COMBAT PHASE', color = Color3.fromRGB(220, 220, 255) },
    { key = 'movementState', label = 'MOVEMENT', color = Color3.fromRGB(180, 210, 240) },
    { key = 'actionId', label = 'MOVE', color = Color3.fromRGB(255, 220, 150) },
    { key = 'comboStep', label = 'COMBO', color = Color3.fromRGB(220, 180, 120) },
    { key = 'defenseState', label = 'DEFENSE', color = Color3.fromRGB(255, 180, 120) },
    { key = 'dodgeState', label = 'DODGE', color = Color3.fromRGB(120, 220, 255) },
    { key = 'pendingInputs', label = 'PENDING', color = Color3.fromRGB(180, 180, 200) },
    { key = 'tagged', label = 'COMBAT TAG', color = Color3.fromRGB(255, 150, 150) },
    { key = 'separator1', label = '', color = Color3.fromRGB(60, 60, 80) },
    { key = 'lastOutcome', label = 'LAST OUTCOME', color = Color3.fromRGB(255, 120, 120) },
    { key = 'resolverOutcome', label = 'RESOLVER', color = Color3.fromRGB(220, 210, 120) },
    { key = 'lastMarker', label = 'MARKER', color = Color3.fromRGB(160, 200, 255) },
    { key = 'serverTimestamp', label = 'SERVER TS', color = Color3.fromRGB(150, 150, 150) },
    { key = 'separator2', label = '', color = Color3.fromRGB(60, 60, 80) },
    { key = 'posture', label = 'POSTURE', color = Color3.fromRGB(220, 180, 100) },
    { key = 'stamina', label = 'STAMINA', color = Color3.fromRGB(100, 220, 180) },
    { key = 'health', label = 'HEALTH', color = Color3.fromRGB(220, 100, 100) },
}

local function getLocalCharacterId(): string?
    local character = localPlayer.Character
    if not character then
        return nil
    end

    return character.Name
end

local function createMainFrame(): Frame
    local frame = Instance.new('Frame')
    frame.Name = 'MainFrame'
    frame.Position = POSITION
    frame.Size = SIZE
    frame.BackgroundColor3 = Color3.fromRGB(10, 10, 15)
    frame.BackgroundTransparency = 0.1
    frame.BorderSizePixel = 0

    local corner = Instance.new('UICorner')
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = frame

    local stroke = Instance.new('UIStroke')
    stroke.Color = Color3.fromRGB(60, 60, 80)
    stroke.Thickness = 1
    stroke.Parent = frame

    local title = Instance.new('TextLabel')
    title.Name = 'Title'
    title.Size = UDim2.new(1, 0, 0, 28)
    title.Position = UDim2.fromOffset(0, 4)
    title.BackgroundTransparency = 1
    title.Text = 'COMBAT DEBUG'
    title.TextColor3 = Color3.fromRGB(255, 200, 100)
    title.TextSize = 14
    title.Font = Enum.Font.GothamBold
    title.Parent = frame

    return frame
end

local function createLabels()
    if not MainFrame then
        return
    end

    local yOffset = 36
    local lineHeight = 14
    local padding = 8

    for _, def in ipairs(LABEL_DEFS) do
        if string.find(def.key, 'separator') then
            local sep = Instance.new('Frame')
            sep.Name = def.key
            sep.Size = UDim2.new(1, -16, 0, 1)
            sep.Position = UDim2.fromOffset(8, yOffset)
            sep.BackgroundColor3 = def.color
            sep.BorderSizePixel = 0
            sep.Parent = MainFrame
            yOffset += lineHeight + 2
        else
            local container = Instance.new('Frame')
            container.Name = `Container_{def.key}`
            container.Size = UDim2.new(1, -16, 0, lineHeight)
            container.Position = UDim2.fromOffset(8, yOffset)
            container.BackgroundTransparency = 1
            container.Parent = MainFrame

            local keyLabel = Instance.new('TextLabel')
            keyLabel.Name = 'Key'
            keyLabel.Size = UDim2.fromScale(0.45, 1)
            keyLabel.BackgroundTransparency = 1
            keyLabel.Text = def.label
            keyLabel.TextColor3 = Color3.fromRGB(120, 120, 140)
            keyLabel.TextSize = 10
            keyLabel.Font = Enum.Font.Gotham
            keyLabel.TextXAlignment = Enum.TextXAlignment.Left
            keyLabel.Parent = container

            local valueLabel = Instance.new('TextLabel')
            valueLabel.Name = 'Value'
            valueLabel.Size = UDim2.fromScale(0.55, 1)
            valueLabel.Position = UDim2.fromScale(0.45, 0)
            valueLabel.BackgroundTransparency = 1
            valueLabel.Text = '-'
            valueLabel.TextColor3 = def.color
            valueLabel.TextSize = 11
            valueLabel.Font = Enum.Font.GothamBold
            valueLabel.TextXAlignment = Enum.TextXAlignment.Right
            valueLabel.Parent = container

            Labels[def.key] = valueLabel
            yOffset += lineHeight + padding
        end
    end

    MainFrame.Size = UDim2.fromOffset(400, yOffset + 12)
end

local function setLabel(key: string, value: string)
    local label = Labels[key]
    if label then
        label.Text = value
    end
end

local function setLabelColor(key: string, color: Color3)
    local label = Labels[key]
    if label then
        label.TextColor3 = color
    end
end

local function formatMetric(current: number?, max: number?): string
    if current == nil or max == nil or max <= 0 then
        return '-'
    end

    local pct = math.floor((current / max) * 100)
    return string.format('%d/%d (%d%%)', math.floor(current), math.floor(max), pct)
end

local function handleCombatStateUpdate(payload)
    if type(payload) ~= 'table' or type(payload.characters) ~= 'table' then
        return
    end

    local nextStates: { [string]: { [string]: any } } = {}
    for _, state in ipairs(payload.characters) do
        if type(state) == 'table' and type(state.characterId) == 'string' then
            nextStates[state.characterId] = state
        end
    end

    latestCharacterStates = nextStates
end

local function handleCombatResult(result)
    if type(result) ~= 'table' then
        return
    end

    latestCombatResult = result
end

local function handleCombatTrace(payload)
    if type(payload) ~= 'table' then
        return
    end

    latestCombatTrace = payload
end

function CombatDebugHUD.update()
    local characterId = getLocalCharacterId()
    if not characterId then
        return
    end

    local combatDebug = CombatController.getDebugInfo()
    local movementDebug = MovementController.getDebugInfo(characterId)
    local characterState = latestCharacterStates[characterId] or {}

    setLabel('combatPhase', tostring(combatDebug.currentPhase or '-'))
    setLabel('movementState', tostring(movementDebug.movementState or movementDebug.state or '-'))
    setLabel('actionId', tostring(combatDebug.moveId or '-'))
    setLabel('comboStep', tostring(combatDebug.comboStep or 0))
    setLabel('defenseState', tostring(characterState.defenseState or '-'))
    setLabel('dodgeState', tostring(movementDebug.dodgeState or '-'))
    setLabel('pendingInputs', tostring(combatDebug.pendingInputs or 0))

    local tagStatus = if movementDebug.isCombatTagged
        then string.format('ACTIVE (%.1fs)', movementDebug.combatTagSecondsRemaining or 0)
        else 'OFF'
    setLabel('tagged', tagStatus)
    setLabelColor(
        'tagged',
        if movementDebug.isCombatTagged
            then Color3.fromRGB(255, 140, 140)
            else Color3.fromRGB(120, 180, 120)
    )

    local outcome = latestCombatResult and latestCombatResult.outcome or '-'
    local resolverOutcome = latestCombatResult and latestCombatResult.resolverOutcome or '-'
    local markerId = latestCombatTrace and latestCombatTrace.markerId
        or combatDebug.lastMarkerId
        or '-'
    local serverTimestamp = latestCombatResult and latestCombatResult.serverTimestamp or nil

    setLabel('lastOutcome', tostring(outcome))
    setLabel('resolverOutcome', tostring(resolverOutcome))
    setLabel('lastMarker', tostring(markerId))
    setLabel(
        'serverTimestamp',
        if serverTimestamp then tostring(math.floor(serverTimestamp)) else '-'
    )

    setLabel(
        'posture',
        formatMetric(characterState.posture, characterState.maxPosture)
    )
    setLabel(
        'stamina',
        formatMetric(movementDebug.stamina, movementDebug.maxStamina)
    )
    setLabel(
        'health',
        formatMetric(characterState.health, characterState.maxHealth)
    )
end

function CombatDebugHUD.init()
    if initialized then
        return
    end
    initialized = true

    local playerGui = localPlayer:WaitForChild('PlayerGui')
    ScreenGui = Instance.new('ScreenGui')
    ScreenGui.Name = 'CombatDebugHUD'
    ScreenGui.ResetOnSpawn = false
    ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    ScreenGui.Enabled = false
    ScreenGui.Parent = playerGui

    MainFrame = createMainFrame()
    MainFrame.Parent = ScreenGui
    createLabels()

    RemoteRegistry.getRemoteEvent('COMBAT_RESULT').OnClientEvent:Connect(handleCombatResult)
    RemoteRegistry.getRemoteEvent('COMBAT_TRACE').OnClientEvent:Connect(handleCombatTrace)
    RemoteRegistry.getRemoteEvent('COMBAT_STATE_UPDATE').OnClientEvent:Connect(
        handleCombatStateUpdate
    )

    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then
            return
        end

        if input.KeyCode == TOGGLE_KEY and ScreenGui then
            ScreenGui.Enabled = not ScreenGui.Enabled
        end
    end)

    RunService.Heartbeat:Connect(function()
        if ScreenGui and ScreenGui.Enabled then
            CombatDebugHUD.update()
        end
    end)
end

return CombatDebugHUD
