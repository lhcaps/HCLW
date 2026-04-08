--[[
	Class definitions.
	DO NOT put runtime state here.
]]

export type ClassData = {
    id: string,
    name: string,
    baseStats: {
        vitality: number,
        attackPower: number,
        armor: number,
    },
    bonusTraits: { string },
}

local ClassConfig: { [string]: ClassData } = {
    warrior = {
        id = 'warrior',
        name = 'Warrior',
        baseStats = {
            vitality = 120,
            attackPower = 18,
            armor = 12,
        },
        bonusTraits = {},
    },
    rogue = {
        id = 'rogue',
        name = 'Rogue',
        baseStats = {
            vitality = 90,
            attackPower = 22,
            armor = 6,
        },
        bonusTraits = {},
    },
    paladin = {
        id = 'paladin',
        name = 'Paladin',
        baseStats = {
            vitality = 140,
            attackPower = 14,
            armor = 18,
        },
        bonusTraits = {},
    },
}

return ClassConfig
