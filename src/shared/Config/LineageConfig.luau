--[[
	Lineage (race) definitions.
	DO NOT put runtime state here.
]]

export type LineageData = {
    id: string,
    name: string,
    statModifiers: {
        vitality: number,
        attackPower: number,
        armor: number,
    },
    resistanceModifiers: {
        physical: number,
        magic: number,
    },
}

local LineageConfig: { [string]: LineageData } = {
    human = {
        id = 'human',
        name = 'Human',
        statModifiers = {
            vitality = 0,
            attackPower = 0,
            armor = 0,
        },
        resistanceModifiers = {
            physical = 0,
            magic = 0,
        },
    },
    elf = {
        id = 'elf',
        name = 'Elf',
        statModifiers = {
            vitality = -10,
            attackPower = 5,
            armor = -2,
        },
        resistanceModifiers = {
            physical = -0.05,
            magic = 0.1,
        },
    },
    dwarf = {
        id = 'dwarf',
        name = 'Dwarf',
        statModifiers = {
            vitality = 15,
            attackPower = 0,
            armor = 5,
        },
        resistanceModifiers = {
            physical = 0.1,
            magic = -0.05,
        },
    },
}

return LineageConfig
