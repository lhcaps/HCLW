--[[
    CombatTagService - authoritative tag lifecycle manager.
]]
-- selene: allow(incorrect_standard_library_use)

local CombatTagRules

if script then
    CombatTagRules = require(script.Parent.Parent.Parent.Shared.Combat.CombatTagRules)
else
    CombatTagRules = require('../../shared/Combat/CombatTagRules')
end

local CombatTagService = {}

local states = {}

function CombatTagService.touch(characterId: string, opponentCharacterId: string, now: number?)
    local timestamp = now or os.clock()
    local existing = states[characterId]
    if existing then
        states[characterId] = CombatTagRules.refresh(existing, timestamp, opponentCharacterId)
        return states[characterId]
    end

    states[characterId] = CombatTagRules.create(timestamp, characterId, opponentCharacterId)
    return states[characterId]
end

function CombatTagService.getState(characterId: string)
    return states[characterId]
end

function CombatTagService.isTagged(characterId: string, now: number?): boolean
    return CombatTagRules.isTagged(states[characterId], now or os.clock())
end

function CombatTagService.getRemainingSeconds(characterId: string, now: number?): number
    return CombatTagRules.secondsRemaining(states[characterId], now or os.clock())
end

function CombatTagService.getHudState(characterId: string, now: number?)
    return CombatTagRules.getHudState(states[characterId], now or os.clock())
end

function CombatTagService.canDeployTraversal(
    characterId: string,
    traversalType: string,
    now: number?
)
    return CombatTagRules.canDeployTraversal(states[characterId], now or os.clock(), traversalType)
end

function CombatTagService.clearExpired(now: number?)
    local timestamp = now or os.clock()
    for characterId, state in pairs(states) do
        if not CombatTagRules.isTagged(state, timestamp) then
            states[characterId] = nil
        end
    end
end

function CombatTagService.clearState(characterId: string)
    states[characterId] = nil
end

function CombatTagService.getAllStates()
    return states
end

function CombatTagService.clearAll()
    table.clear(states)
end

return CombatTagService
