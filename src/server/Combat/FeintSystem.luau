--[[
    FeintSystem - move-definition aware feint validation and anti-spam lockout.
]]
-- selene: allow(incorrect_standard_library_use)

local FeintSystem = {}

local FEINT_STAMINA_COST = 6
local FEINT_LOCKOUT_SECONDS = 0.18

local lastFeintAt: { [string]: number } = {}

local ActionGraph
local TelemetryService

if script then
    ActionGraph = require(script.Parent.ActionGraph)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
else
    ActionGraph = require('./ActionGraph')
    TelemetryService = require('../Services/TelemetryService')
end

function FeintSystem.getStaminaCost(): number
    return FEINT_STAMINA_COST
end

function FeintSystem.getLockoutSeconds(): number
    return FEINT_LOCKOUT_SECONDS
end

function FeintSystem.canFeint(characterId: string): (boolean, string?)
    local state = ActionGraph.getState(characterId)
    if not state or not state.moveId then
        return false, 'feint_no_move'
    end

    local now = os.clock()
    local lastFeint = lastFeintAt[characterId]
    if lastFeint and now - lastFeint < FEINT_LOCKOUT_SECONDS then
        return false, 'feint_lockout'
    end

    local move = ActionGraph.getCurrentMove(characterId)
    if not move or not move.feintable then
        return false, 'feint_illegal_phase'
    end

    if ActionGraph.isPastCommit(characterId) then
        return false, 'feint_illegal_phase'
    end

    local phase = ActionGraph.getCurrentPhase(characterId)
    if phase ~= 'startup' and phase ~= 'preCommit' then
        return false, 'feint_illegal_phase'
    end

    if not ActionGraph.isWindowOpen(characterId, 'feint') then
        return false, 'feint_illegal_window'
    end

    return true, nil
end

function FeintSystem.tryFeint(
    characterId: string,
    spendStamina: (amount: number) -> boolean
): (boolean, string?)
    local valid, reason = FeintSystem.canFeint(characterId)
    if not valid then
        return false, reason
    end

    if not spendStamina(FEINT_STAMINA_COST) then
        return false, 'feint_insufficient_stamina'
    end

    lastFeintAt[characterId] = os.clock()

    TelemetryService.emitFeint(characterId, true, nil, nil)

    return true, nil
end

function FeintSystem.clear(characterId: string)
    lastFeintAt[characterId] = nil
end

function FeintSystem.clearAll()
    table.clear(lastFeintAt)
end

return FeintSystem
