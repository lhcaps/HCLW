local RunService = game:GetService('RunService')

local GameConfig = require(script.Parent.Parent.Shared.Config.GameConfig)

local MovementController = require(script.Parent.Controllers.MovementController)
local CombatController = require(script.Parent.Controllers.CombatController)
local CombatInputController = require(script.Parent.Controllers.CombatInputController)

local function initOptionalModule(label: string, resolver: () -> any)
    local requireOk, moduleOrErr = pcall(resolver)
    if not requireOk then
        warn(string.format('[ClientBootstrap] %s require failed: %s', label, tostring(moduleOrErr)))
        return
    end

    if type(moduleOrErr) ~= 'table' or type(moduleOrErr.init) ~= 'function' then
        warn(string.format('[ClientBootstrap] %s has no init()', label))
        return
    end

    local initOk, initErr = pcall(moduleOrErr.init)
    if not initOk then
        warn(string.format('[ClientBootstrap] %s.init failed: %s', label, tostring(initErr)))
    end
end

MovementController.init()
CombatController.init()
CombatInputController.init()

if GameConfig.debug.proceduralCombatPresentationEnabled then
    initOptionalModule('ProceduralCombatPresentation', function()
        return require(script.Parent.Combat.ProceduralCombatPresentation)
    end)
end

initOptionalModule('CombatDebugHUD', function()
    return require(script.Parent.UI.Debug.CombatDebugHUD)
end)

if GameConfig.debug.movementDebugPanelEnabled then
    initOptionalModule('MovementDebugPanel', function()
        return require(script.Parent.UI.Debug.MovementDebugPanel)
    end)
end

if RunService:IsStudio() and GameConfig.debug.studioDevPanelEnabled then
    initOptionalModule('StudioDevPanel', function()
        return require(script.Parent.UI.Debug.StudioDevPanel)
    end)
end
