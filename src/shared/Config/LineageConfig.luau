--[[
    Lineage definitions aligned to the blueprint canon.
    Legacy ids remain as migration aliases only.
]]

export type LineageData = {
    id: string,
    name: string,
    statModifiers: {
        vitality: number,
        attackPower: number,
        armor: number,
        posture: number,
    },
    resistanceModifiers: {
        physical: number,
        corruption: number,
        attrition: number,
    },
    doctrineTags: { string },
    combatBias: {
        pressureRecovery: number,
        combatTagExtension: number,
        cleanEvadeConversion: number,
        attritionFloor: number,
    },
    corruptionBehavior: {
        tolerance: number,
        thresholdShift: number,
        severityMitigation: number,
    },
    passive: string,
    legacyAliasOf: string?,
}

local LineageConfig: { [string]: LineageData } = {
    human = {
        id = 'human',
        name = 'Human',
        statModifiers = {
            vitality = 0,
            attackPower = 0,
            armor = 0,
            posture = 0,
        },
        resistanceModifiers = {
            physical = 0,
            corruption = 0,
            attrition = 0.05,
        },
        doctrineTags = { 'adaptable', 'stable', 'chronicle_writer' },
        combatBias = {
            pressureRecovery = 1.0,
            combatTagExtension = 1.0,
            cleanEvadeConversion = 1.0,
            attritionFloor = 1.0,
        },
        corruptionBehavior = {
            tolerance = 1.0,
            thresholdShift = 0,
            severityMitigation = 1.0,
        },
        passive = 'Most stable baseline. Adapts to any class-traits build without forcing extremes.',
    },
    beastborn = {
        id = 'beastborn',
        name = 'Beastborn',
        statModifiers = {
            vitality = 6,
            attackPower = 4,
            armor = -2,
            posture = 4,
        },
        resistanceModifiers = {
            physical = 0.05,
            corruption = -0.05,
            attrition = 0,
        },
        doctrineTags = { 'chase', 'reengage', 'tagged_hunter' },
        combatBias = {
            pressureRecovery = 1.1,
            combatTagExtension = 1.15,
            cleanEvadeConversion = 1.1,
            attritionFloor = 0.9,
        },
        corruptionBehavior = {
            tolerance = 0.9,
            thresholdShift = -5,
            severityMitigation = 1.0,
        },
        passive = 'Recovers tempo well but risks higher corruption drift. Excels at chase and re-engage.',
    },
    abyssal = {
        id = 'abyssal',
        name = 'Abyssal',
        statModifiers = {
            vitality = -4,
            attackPower = 8,
            armor = -2,
            posture = 2,
        },
        resistanceModifiers = {
            physical = -0.05,
            corruption = 0.1,
            attrition = -0.05,
        },
        doctrineTags = { 'abyssal_leverage', 'risk_taker', 'marked_burst' },
        combatBias = {
            pressureRecovery = 0.95,
            combatTagExtension = 0.9,
            cleanEvadeConversion = 0.85,
            attritionFloor = 0.85,
        },
        corruptionBehavior = {
            tolerance = 1.2,
            thresholdShift = 10,
            severityMitigation = 0.85,
        },
        passive = 'Leans into corruption pressure and volatile spikes. Opens synergy with dangerous traits.',
    },
    elf = {
        id = 'elf',
        name = 'Elf',
        statModifiers = {
            vitality = -4,
            attackPower = 8,
            armor = -2,
            posture = 2,
        },
        resistanceModifiers = {
            physical = -0.05,
            corruption = 0.1,
            attrition = -0.05,
        },
        doctrineTags = { 'abyssal_leverage', 'risk_taker', 'marked_burst' },
        combatBias = {
            pressureRecovery = 0.95,
            combatTagExtension = 0.9,
            cleanEvadeConversion = 0.85,
            attritionFloor = 0.85,
        },
        corruptionBehavior = {
            tolerance = 1.2,
            thresholdShift = 10,
            severityMitigation = 0.85,
        },
        passive = 'Legacy alias for Abyssal.',
        legacyAliasOf = 'abyssal',
    },
    dwarf = {
        id = 'dwarf',
        name = 'Dwarf',
        statModifiers = {
            vitality = 6,
            attackPower = 4,
            armor = -2,
            posture = 4,
        },
        resistanceModifiers = {
            physical = 0.05,
            corruption = -0.05,
            attrition = 0,
        },
        doctrineTags = { 'chase', 'reengage', 'tagged_hunter' },
        combatBias = {
            pressureRecovery = 1.1,
            combatTagExtension = 1.15,
            cleanEvadeConversion = 1.1,
            attritionFloor = 0.9,
        },
        corruptionBehavior = {
            tolerance = 0.9,
            thresholdShift = -5,
            severityMitigation = 1.0,
        },
        passive = 'Legacy alias for Beastborn.',
        legacyAliasOf = 'beastborn',
    },
}

return LineageConfig
