--[[
    CombatController bootstrap module.
    Keeps predicted combat timeline updated; input bindings live in CombatInputController.
]]

local RunService = game:GetService('RunService')

local Shared = require(script.Parent.CombatControllerShared)

local CombatController = {}
local initialized = false

local function startTimelineUpdate()
    RunService.RenderStepped:Connect(function()
        Shared.updateTimeline()
    end)
end

function CombatController.init()
    if initialized then
        return
    end
    initialized = true

    Shared.init()
    startTimelineUpdate()
end

return CombatController
