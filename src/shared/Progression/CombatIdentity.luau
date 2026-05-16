--[[
    CombatIdentity — derived combat stats computed from class, lineage, and weapon.
    Shared between client and server. Does not include runtime modifiers (traits, corruption).
]]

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

local BASE_HEALTH = 100
local BASE_POSTURE = 100
local BASE_STAGGER_DURATION = 0.8
local BASE_GUARD_BREAK_THRESHOLD = 100

local CombatIdentityModule = {}

function CombatIdentityModule.deriveStats(
    _classId: string,
    _lineageId: string,
    _weaponId: string,
    classDoctrine,
    lineageConfig
): DerivedCombatStats
    local doctrine = classDoctrine or {}
    local lineage = lineageConfig or {}

    local maxPosture = BASE_POSTURE
    if doctrine.postureStability then
        maxPosture = math.floor(maxPosture * doctrine.postureStability)
    end

    local staggerDuration = BASE_STAGGER_DURATION
    if doctrine.staggerResistance then
        staggerDuration = BASE_STAGGER_DURATION * (1 - doctrine.staggerResistance)
    end

    local guardEfficiency = doctrine.guardEfficiency or 1

    return {
        maxHealth = BASE_HEALTH,
        maxPosture = maxPosture,
        guardEfficiency = guardEfficiency,
        postureBreakThreshold = BASE_GUARD_BREAK_THRESHOLD,
        staggerDuration = staggerDuration,
        staggerResistance = doctrine.staggerResistance or 0,
        dodgeStaminaBase = 18,
        feintStaminaCost = 10,
        parryReward = 12,
        recoverySpeedMult = doctrine.recoveryAgility or 1,
        attritionResistance = lineage.attritionResistance or 0,
    }
end

function CombatIdentityModule.getMaxPostureWithClass(weaponArchetype: string, classDoctrine): number
    local archetypePosture: { [string]: number } = {
        sword = 100,
        axe = 120,
        hammer = 150,
        spear = 90,
        fist = 80,
        bow = 85,
    }
    local base = archetypePosture[weaponArchetype] or 100
    if classDoctrine and classDoctrine.postureStability then
        return math.floor(base * classDoctrine.postureStability)
    end
    return base
end

return CombatIdentityModule
