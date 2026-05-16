--[[
    Pure progression helpers for classes, lineages, traits, and corruption.
]]
-- selene: allow(incorrect_standard_library_use)

export type DerivedCombatStats = {
    maxHealth: number,
    maxPosture: number,
    guardEfficiency: number,
    postureBreakThreshold: number,
    staggerDuration: number,
    staggerResistance: number,
    dodgeStaminaBase: number,
    feintStaminaCost: number,
    parryReward: number,
    recoverySpeedMult: number,
    attritionResistance: number,
}

local ClassConfig
local LineageConfig
local TraitConfig
local GameConfig
local CombatIdentityModule

if script then
    ClassConfig = require(script.Parent.Parent.Config.ClassConfig)
    LineageConfig = require(script.Parent.Parent.Config.LineageConfig)
    TraitConfig = require(script.Parent.Parent.Config.TraitConfig)
    GameConfig = require(script.Parent.Parent.Config.GameConfig)
    CombatIdentityModule = require(script.Parent.Parent.Progression.CombatIdentity)
else
    ClassConfig = require('../Config/ClassConfig')
    LineageConfig = require('../Config/LineageConfig')
    TraitConfig = require('../Config/TraitConfig')
    GameConfig = require('../Config/GameConfig')
    CombatIdentityModule = require('./CombatIdentity')
end

local ProgressionRules = {}

function ProgressionRules.resolveCanonicalClassId(classId: string): string
    local classData = ClassConfig[classId]
    if classData and classData.legacyAliasOf then
        return classData.legacyAliasOf
    end
    return classId
end

function ProgressionRules.resolveCanonicalLineageId(lineageId: string): string
    local lineageData = LineageConfig[lineageId]
    if lineageData and lineageData.legacyAliasOf then
        return lineageData.legacyAliasOf
    end
    return lineageId
end

function ProgressionRules.validateTraits(traitIds: { string }): (boolean, string?)
    local seen = {}
    for _, traitId in ipairs(traitIds) do
        if seen[traitId] then
            return false, 'duplicate_trait'
        end
        seen[traitId] = true
    end

    for _, traitId in ipairs(traitIds) do
        local trait = TraitConfig[traitId]
        if not trait then
            return false, 'unknown_trait'
        end
        for _, blocked in ipairs(trait.incompatibleWith) do
            if seen[blocked] then
                return false, 'incompatible_traits'
            end
        end
    end

    return true, nil
end

function ProgressionRules.assembleBaseStats(
    classId: string,
    lineageId: string
): {
    vitality: number,
    attackPower: number,
    armor: number,
    posture: number,
}
    local classData = ClassConfig[ProgressionRules.resolveCanonicalClassId(classId)]
    local lineageData = LineageConfig[ProgressionRules.resolveCanonicalLineageId(lineageId)]

    local vitality = 100 + classData.statBias.vitality + lineageData.statModifiers.vitality
    local attackPower = 10 + classData.statBias.attackPower + lineageData.statModifiers.attackPower
    local armor = 5 + classData.statBias.armor + lineageData.statModifiers.armor
    local posture = 100 + classData.statBias.posture + lineageData.statModifiers.posture

    return {
        vitality = vitality,
        attackPower = attackPower,
        armor = armor,
        posture = posture,
    }
end

function ProgressionRules.getCorruptionBand(value: number): string
    local bands = GameConfig.corruptionBands
    if value >= bands.terminal then
        return 'terminal'
    end
    if value >= bands.volatile then
        return 'volatile'
    end
    if value >= bands.pressured then
        return 'pressured'
    end
    return 'calm'
end

function ProgressionRules.assembleDerivedStats(
    classId: string,
    lineageId: string,
    weaponId: string?
): DerivedCombatStats
    local canonicalClass = ProgressionRules.resolveCanonicalClassId(classId)
    local canonicalLineage = ProgressionRules.resolveCanonicalLineageId(lineageId)
    local classData = ClassConfig[canonicalClass]
    local lineageData = LineageConfig[canonicalLineage]

    return CombatIdentityModule.deriveStats(
        canonicalClass,
        canonicalLineage,
        weaponId or 'sword_basic',
        classData,
        lineageData
    )
end

function ProgressionRules.getTraitCategoryCount(traitIds: { string }): {
    doctrine: number,
    instinct: number,
    scar: number,
}
    local counts = { doctrine = 0, instinct = 0, scar = 0 }
    for _, traitId in ipairs(traitIds) do
        local trait = TraitConfig[traitId]
        if trait then
            local category = trait.category
            if category == 'doctrine' or category == 'instinct' or category == 'scar' then
                counts[category] = (counts[category] or 0) + 1
            end
        end
    end
    return counts
end

return ProgressionRules
