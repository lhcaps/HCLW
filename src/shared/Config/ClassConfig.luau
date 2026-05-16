--[[
    Class definitions aligned to the blueprint canon.
    Legacy ids remain as migration aliases only.
]]

export type ClassResourceBias = 'tempo' | 'pressure' | 'discipline'

export type ClassData = {
    id: string,
    name: string,
    statBias: {
        vitality: number,
        attackPower: number,
        armor: number,
        posture: number,
    },
    resourceBias: ClassResourceBias,
    weakness: string,
    allowedWeaponArchetypes: { string },
    legacyAliasOf: string?,
}

local ClassConfig: { [string]: ClassData } = {
    vanguard = {
        id = 'vanguard',
        name = 'Vanguard',
        statBias = {
            vitality = 26,
            attackPower = 12,
            armor = 18,
            posture = 22,
        },
        resourceBias = 'discipline',
        weakness = 'Slowest recovery profile under repeated feints.',
        allowedWeaponArchetypes = { 'sword', 'axe' },
    },
    duelist = {
        id = 'duelist',
        name = 'Duelist',
        statBias = {
            vitality = 16,
            attackPower = 18,
            armor = 10,
            posture = 14,
        },
        resourceBias = 'tempo',
        weakness = 'Loses long guard-pressure trades if commitment reads fail.',
        allowedWeaponArchetypes = { 'sword', 'axe' },
    },
    arcanist = {
        id = 'arcanist',
        name = 'Arcanist',
        statBias = {
            vitality = 14,
            attackPower = 20,
            armor = 8,
            posture = 12,
        },
        resourceBias = 'pressure',
        weakness = 'Low armor and posture punish greedy strings.',
        allowedWeaponArchetypes = { 'sword' },
    },
    warrior = {
        id = 'warrior',
        name = 'Warrior',
        statBias = {
            vitality = 26,
            attackPower = 12,
            armor = 18,
            posture = 22,
        },
        resourceBias = 'discipline',
        weakness = 'Legacy alias for Vanguard.',
        allowedWeaponArchetypes = { 'sword', 'axe' },
        legacyAliasOf = 'vanguard',
    },
    rogue = {
        id = 'rogue',
        name = 'Rogue',
        statBias = {
            vitality = 16,
            attackPower = 18,
            armor = 10,
            posture = 14,
        },
        resourceBias = 'tempo',
        weakness = 'Legacy alias for Duelist.',
        allowedWeaponArchetypes = { 'sword', 'axe' },
        legacyAliasOf = 'duelist',
    },
    paladin = {
        id = 'paladin',
        name = 'Paladin',
        statBias = {
            vitality = 14,
            attackPower = 20,
            armor = 8,
            posture = 12,
        },
        resourceBias = 'pressure',
        weakness = 'Legacy alias for Arcanist.',
        allowedWeaponArchetypes = { 'sword' },
        legacyAliasOf = 'arcanist',
    },
}

return ClassConfig
