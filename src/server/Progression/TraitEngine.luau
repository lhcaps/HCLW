--[[
    TraitEngine — server-side trait trigger system.
    Binds trait hooks to combat/movement/corruption events.
    Traits are identity modifiers: they change decisions, not just numbers.
]]

local TraitConfig
local TelemetryService

if script then
    TraitConfig = require(script.Parent.Parent.Parent.Shared.Config.TraitConfig)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
else
    TraitConfig = require('../../shared/Config/TraitConfig')
    TelemetryService = require('../Services/TelemetryService')
end

local TraitEngine = {}

export type TraitInstance = {
    traitId: string,
    stackCount: number,
    activatedAt: number,
    procCount: number,
}

local activeTraits: { [string]: { [string]: TraitInstance } } = {}
local traitEffectModifiers: { [string]: { [string]: number } } = {}

function TraitEngine.registerTraits(characterId: string, traitIds: { string })
    activeTraits[characterId] = {}
    traitEffectModifiers[characterId] = {}

    for _, traitId in ipairs(traitIds) do
        local trait = TraitConfig[traitId]
        if not trait then
            continue
        end

        activeTraits[characterId][traitId] = {
            traitId = traitId,
            stackCount = 0,
            activatedAt = os.clock(),
            procCount = 0,
        }

        if trait.effectHook then
            traitEffectModifiers[characterId][trait.effectHook] = 0
        end

        TelemetryService.emit('trait_registered', {
            characterId = characterId,
            traitId = traitId,
            category = trait.category,
            tier = trait.tier,
        })
    end
end

function TraitEngine.unregisterTraits(characterId: string)
    activeTraits[characterId] = nil
    traitEffectModifiers[characterId] = nil
end

function TraitEngine.isTraitActive(characterId: string, traitId: string): boolean
    local traits = activeTraits[characterId]
    return traits ~= nil and traits[traitId] ~= nil
end

function TraitEngine.getActiveTraitIds(characterId: string): { string }
    local traits = activeTraits[characterId]
    if not traits then
        return {}
    end
    local ids: { string } = {}
    for traitId, _ in pairs(traits) do
        table.insert(ids, traitId)
    end
    return ids
end

function TraitEngine.getTraitModifier(characterId: string, hook: string): number
    local modifiers = traitEffectModifiers[characterId]
    if not modifiers then
        return 0
    end
    return modifiers[hook] or 0
end

function TraitEngine.applyModifier(characterId: string, hook: string, amount: number)
    if not traitEffectModifiers[characterId] then
        traitEffectModifiers[characterId] = {}
    end
    traitEffectModifiers[characterId][hook] = (traitEffectModifiers[characterId][hook] or 0)
        + amount
end

function TraitEngine.onPerfectParry(
    characterId: string,
    context: { quality: string?, correlationId: string? }?
)
    local traits = activeTraits[characterId]
    if not traits then
        return
    end

    for traitId, instance in pairs(traits) do
        local trait = TraitConfig[traitId]
        if not trait then
            continue
        end
        if trait.effectHook == 'postureRefundBonus' then
            TraitEngine.applyModifier(characterId, 'postureRefundBonus', 0.08)
            instance.procCount += 1
            TelemetryService.emit('trait_proc', {
                characterId = characterId,
                traitId = traitId,
                trigger = 'on_perfect_parry',
                hook = trait.effectHook,
                procCount = instance.procCount,
                correlationId = if context then context.correlationId else nil,
            })
        elseif trait.effectHook == 'postureBurstAfterParry' then
            TraitEngine.applyModifier(characterId, 'postureBurstAfterParry', 0.25)
            instance.procCount += 1
            TelemetryService.emit('trait_proc', {
                characterId = characterId,
                traitId = traitId,
                trigger = 'on_perfect_parry',
                hook = trait.effectHook,
                procCount = instance.procCount,
                correlationId = if context then context.correlationId else nil,
            })
        end
    end
end

function TraitEngine.onBlock(characterId: string, _context: { correlationId: string? }?)
    local traits = activeTraits[characterId]
    if not traits then
        return
    end

    for traitId, instance in pairs(traits) do
        local trait = TraitConfig[traitId]
        if not trait then
            continue
        end
        if trait.effectHook == 'postureRegenDelayMult' then
            TraitEngine.applyModifier(characterId, 'postureRegenDelayMult', 0.15)
            instance.procCount += 1
        end
    end
end

function TraitEngine.onCleanEvade(characterId: string, context: { correlationId: string? }?)
    local traits = activeTraits[characterId]
    if not traits then
        return
    end

    for traitId, instance in pairs(traits) do
        local trait = TraitConfig[traitId]
        if not trait then
            continue
        end
        if trait.effectHook == 'dodgeStaminaRef' then
            TraitEngine.applyModifier(characterId, 'dodgeStaminaRef', 3)
            instance.procCount += 1
            TelemetryService.emit('trait_proc', {
                characterId = characterId,
                traitId = traitId,
                trigger = 'on_clean_evade',
                hook = trait.effectHook,
                procCount = instance.procCount,
                correlationId = if context then context.correlationId else nil,
            })
        end
    end
end

function TraitEngine.onHitTaken(characterId: string, _context: { correlationId: string? }?)
    local traits = activeTraits[characterId]
    if not traits then
        return
    end

    for traitId, instance in pairs(traits) do
        local trait = TraitConfig[traitId]
        if not trait then
            continue
        end
        if trait.effectHook == 'postureDamageOnNextAttack' then
            TraitEngine.applyModifier(characterId, 'postureDamageOnNextAttack', 5)
            instance.procCount += 1
        end
    end
end

function TraitEngine.onCorruptionThreshold(characterId: string, oldBand: string, newBand: string)
    local traits = activeTraits[characterId]
    if not traits then
        return
    end

    for traitId, instance in pairs(traits) do
        local trait = TraitConfig[traitId]
        if not trait then
            continue
        end
        if trait.effectHook == 'corruptionRewardMult' then
            instance.procCount += 1
            TelemetryService.emit('trait_proc', {
                characterId = characterId,
                traitId = traitId,
                trigger = 'on_corruption_threshold',
                oldBand = oldBand,
                newBand = newBand,
                procCount = instance.procCount,
            })
        elseif trait.effectHook == 'pressureOutputMult' then
            TraitEngine.applyModifier(characterId, 'pressureOutputMult', 0.15)
            instance.procCount += 1
            TelemetryService.emit('trait_proc', {
                characterId = characterId,
                traitId = traitId,
                trigger = 'on_corruption_threshold',
                oldBand = oldBand,
                newBand = newBand,
                procCount = instance.procCount,
            })
        end
    end
end

function TraitEngine.onNearDeath(characterId: string)
    local traits = activeTraits[characterId]
    if not traits then
        return
    end

    for traitId, instance in pairs(traits) do
        local trait = TraitConfig[traitId]
        if not trait then
            continue
        end
        if trait.effectHook == 'postureReliefOnDanger' then
            TraitEngine.applyModifier(characterId, 'postureReliefOnDanger', 0.3)
            instance.procCount += 1
            TelemetryService.emit('trait_proc', {
                characterId = characterId,
                traitId = traitId,
                trigger = 'on_near_death',
                procCount = instance.procCount,
            })
        end
    end
end

function TraitEngine.onFinisher(characterId: string, targetClassId: string?)
    local traits = activeTraits[characterId]
    if not traits then
        return
    end

    for traitId, instance in pairs(traits) do
        local trait = TraitConfig[traitId]
        if not trait then
            continue
        end
        if trait.effectHook == 'chronicleWeightBonus' then
            instance.procCount += 1
            TelemetryService.emit('trait_proc', {
                characterId = characterId,
                traitId = traitId,
                trigger = 'on_finisher',
                targetClassId = targetClassId,
                procCount = instance.procCount,
            })
        end
    end
end

function TraitEngine.getTraitSummary(characterId: string): {
    activeTraits: { string },
    totalCorruptionTag: number,
    totalProcCount: number,
}
    local traits = activeTraits[characterId]
    local active: { string } = {}
    local corruptionTagCount = 0
    local totalProc = 0

    if traits then
        for traitId, instance in pairs(traits) do
            table.insert(active, traitId)
            local trait = TraitConfig[traitId]
            if trait and trait.corruptionTag then
                corruptionTagCount += 1
            end
            totalProc += instance.procCount
        end
    end

    return {
        activeTraits = active,
        totalCorruptionTag = corruptionTagCount,
        totalProcCount = totalProc,
    }
end

function TraitEngine.hasCorruptionTaggedTrait(characterId: string): boolean
    local traits = activeTraits[characterId]
    if not traits then
        return false
    end
    for traitId, _ in pairs(traits) do
        local trait = TraitConfig[traitId]
        if trait and trait.corruptionTag then
            return true
        end
    end
    return false
end

function TraitEngine.clearAll()
    table.clear(activeTraits)
    table.clear(traitEffectModifiers)
end

return TraitEngine
