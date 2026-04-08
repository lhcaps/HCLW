--[[
	Trait definitions.
	DO NOT put runtime state here.
]]

export type TraitData = {
    id: string,
    name: string,
    tier: number,
    effect: string,
}

local TraitConfig: { [string]: TraitData } = {
    -- Tier 1 traits
    vigorous = {
        id = 'vigorous',
        name = 'Vigorous',
        tier = 1,
        effect = '+10 Max Health',
    },
    keen = {
        id = 'keen',
        name = 'Keen',
        tier = 1,
        effect = '+5% Attack Speed',
    },
    steadfast = {
        id = 'steadfast',
        name = 'Steadfast',
        tier = 1,
        effect = '+5% Stagger Resistance',
    },

    -- Tier 2 traits
    brutal = {
        id = 'brutal',
        name = 'Brutal',
        tier = 2,
        effect = '+15% Posture Damage',
    },
    quick = {
        id = 'quick',
        name = 'Quick',
        tier = 2,
        effect = '+0.1s Parry Window',
    },
    resilient = {
        id = 'resilient',
        name = 'Resilient',
        tier = 2,
        effect = '+5 Max Posture',
    },

    -- Tier 3 traits
    berserker = {
        id = 'berserker',
        name = 'Berserker',
        tier = 3,
        effect = '+20% Damage Below 30% HP',
    },
    iron_will = {
        id = 'iron_will',
        name = 'Iron Will',
        tier = 3,
        effect = 'Cannot be Staggered for 2s After Parry',
    },
}

return TraitConfig
