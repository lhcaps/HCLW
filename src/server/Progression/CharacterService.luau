--[[
    CharacterService - class, lineage, trait, and loadout assembly.
    Handles validation, stat assembly, and snapshot building for character creation and loading.
]]

local ClassConfig
local TraitConfig
local LineageConfig
local ProgressionRules
local ClassDoctrine

if script then
    ClassConfig = require(script.Parent.Parent.Parent.Shared.Config.ClassConfig)
    TraitConfig = require(script.Parent.Parent.Parent.Shared.Config.TraitConfig)
    LineageConfig = require(script.Parent.Parent.Parent.Shared.Config.LineageConfig)
    ProgressionRules = require(script.Parent.Parent.Parent.Shared.Progression.ProgressionRules)
    ClassDoctrine = require(script.Parent.Parent.Parent.Shared.Progression.ClassDoctrine)
else
    ClassConfig = require('../../shared/Config/ClassConfig')
    TraitConfig = require('../../shared/Config/TraitConfig')
    LineageConfig = require('../../shared/Config/LineageConfig')
    ProgressionRules = require('../../shared/Progression/ProgressionRules')
    ClassDoctrine = require('../../shared/Progression/ClassDoctrine')
end

local CharacterService = {}

function CharacterService.validateLoadout(
    classId: string,
    lineageId: string,
    traitIds: { string }
): (boolean, string?)
    local canonicalClassId = ProgressionRules.resolveCanonicalClassId(classId)
    local canonicalLineageId = ProgressionRules.resolveCanonicalLineageId(lineageId)
    local classData = ClassConfig[canonicalClassId]
    if not classData then
        return false, 'unknown_class'
    end
    local lineageData = LineageConfig[canonicalLineageId]
    if not lineageData then
        return false, 'unknown_lineage'
    end

    if #traitIds > 3 then
        return false, 'too_many_traits'
    end

    local categoryCounts = ProgressionRules.getTraitCategoryCount(traitIds)
    if categoryCounts.doctrine > 1 then
        return false, 'too_many_doctrine_traits'
    end
    if categoryCounts.instinct > 1 then
        return false, 'too_many_instinct_traits'
    end
    if categoryCounts.scar > 1 then
        return false, 'too_many_scar_traits'
    end

    local traitsValid, traitReason = ProgressionRules.validateTraits(traitIds)
    if not traitsValid then
        return false, traitReason
    end

    return true, nil
end

function CharacterService.buildCharacterSnapshot(
    classId: string,
    lineageId: string,
    traitIds: { string },
    weaponId: string?
): {
    classId: string,
    lineageId: string,
    traits: { string },
    stats: {
        vitality: number,
        attackPower: number,
        armor: number,
        posture: number,
    },
    derivedStats: {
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
    },
    doctrineTags: { string },
    biasProfile: { high: { string }, mid: { string }, low: { string } },
    lineageDoctrineTags: { string },
    traitCategories: { doctrine: number, instinct: number, scar: number },
}
    local canonicalClass = ProgressionRules.resolveCanonicalClassId(classId)
    local canonicalLineage = ProgressionRules.resolveCanonicalLineageId(lineageId)
    local classData = ClassConfig[canonicalClass]
    local lineageData = LineageConfig[canonicalLineage]

    local stats = ProgressionRules.assembleBaseStats(classId, lineageId)
    local derivedStats = ProgressionRules.assembleDerivedStats(classId, lineageId, weaponId)

    local traits: { string } = {}
    for _, traitId in ipairs(traitIds) do
        if TraitConfig[traitId] then
            table.insert(traits, traitId)
        end
    end

    local doctrineTags: { string } = {}
    local biasProfile = { high = {}, mid = {}, low = {} }
    if classData then
        local doctrine = ClassDoctrine.get(canonicalClass)
        if doctrine then
            doctrineTags = doctrine.doctrineTags
            biasProfile = doctrine.biasProfile
        end
    end

    local lineageDoctrineTags: { string } = {}
    if lineageData and (lineageData :: any).doctrineTags then
        lineageDoctrineTags = (lineageData :: any).doctrineTags
    end

    local traitCategories = ProgressionRules.getTraitCategoryCount(traitIds)

    return {
        classId = canonicalClass,
        lineageId = canonicalLineage,
        traits = traits,
        stats = stats,
        derivedStats = derivedStats,
        doctrineTags = doctrineTags,
        biasProfile = biasProfile,
        lineageDoctrineTags = lineageDoctrineTags,
        traitCategories = traitCategories,
    }
end

function CharacterService.getClassDoctrineSummary(classId: string): {
    id: string,
    doctrineTags: { string },
    preferredMoveTags: { string },
    restrictedMoveTags: { string },
    weakness: string,
}?
    local canonical = ProgressionRules.resolveCanonicalClassId(classId)
    local doctrine = ClassDoctrine.get(canonical)
    if not doctrine then
        return nil
    end
    return {
        id = doctrine.id,
        doctrineTags = doctrine.doctrineTags,
        preferredMoveTags = doctrine.preferredMoveTags,
        restrictedMoveTags = doctrine.restrictedMoveTags,
        weakness = doctrine.weakness,
    }
end

function CharacterService.getLineageSummary(lineageId: string): {
    id: string,
    doctrineTags: { string },
    passive: string,
}?
    local canonical = ProgressionRules.resolveCanonicalLineageId(lineageId)
    local lineage = LineageConfig[canonical]
    if not lineage then
        return nil
    end
    return {
        id = lineage.id,
        doctrineTags = if (lineage :: any).doctrineTags then (lineage :: any).doctrineTags else {},
        passive = lineage.passive,
    }
end

function CharacterService.getTraitInfo(traitId: string)
    return TraitConfig[traitId]
end

return CharacterService
