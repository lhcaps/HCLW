local RunService = game:GetService('RunService')

if not RunService:IsStudio() then
    return
end

local GameConfig = require(script.Parent.Parent.Shared.Config.GameConfig)

if not GameConfig.debug.devHarness.autoRunInStudio then
    return
end

local DevHarness = require(script.Parent.DevHarness)
DevHarness.runAll()
