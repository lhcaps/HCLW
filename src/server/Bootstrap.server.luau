local GameConfig = require(script.Parent.Parent.Shared.Config.GameConfig)
local RemoteRegistry = require(script.Parent.Parent.Shared.Net.RemoteRegistry)
local TelemetryService = require(script.Parent.Services.TelemetryService)
local BodyInteractionService = require(script.Parent.Services.BodyInteractionService)
local Services = require(script.Parent.Services)

TelemetryService.setVerbose(GameConfig.debug.telemetryVerbose)
RemoteRegistry.initialize()

local function initRequired(label: string, callback: () -> ())
    local ok, err = pcall(callback)
    if ok then
        return
    end

    error(string.format('[Bootstrap] %s failed: %s', label, tostring(err)))
end

initRequired('CombatService.init', function()
    Services.CombatService.init()
end)

initRequired('MovementService.init', function()
    Services.MovementService.init()
end)

initRequired('BodyInteractionService.init', function()
    BodyInteractionService.init()
end)

if GameConfig.debug.studioDevPanelEnabled then
    local playtestRequireOk, playtestOrErr = pcall(function()
        return require(script.Parent.PlaytestSceneService)
    end)

    if not playtestRequireOk then
        warn('[Bootstrap] PlaytestSceneService require failed:', playtestOrErr)
        return
    end

    local playtestInitOk, playtestInitErr = pcall(function()
        playtestOrErr.init()
    end)
    if not playtestInitOk then
        warn('[Bootstrap] PlaytestSceneService.init failed:', playtestInitErr)
    end
end
