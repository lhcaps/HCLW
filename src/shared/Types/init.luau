--[[
	Core type definitions for HCLW.
	Types here are server, client, and shared.
]]

export type PlayerData = {
    -- Session
    sessionId: string,
    characterId: string,
    lastSaved: number,

    -- Progression
    level: number,
    experience: number,

    -- Loadout
    lineageId: string,
    classId: string,
    weaponId: string,

    -- Stats
    vitality: number,
    armor: number,
    attackPower: number,

    -- Inventory
    inventory: { [string]: number },
}

export type CharacterState = {
    health: number,
    maxHealth: number,
    posture: number,
    maxPosture: number,
    staggered: boolean,
    dead: boolean,
}

export type CombatHitResult = {
    parried: boolean,
    blocked: boolean,
    crit: boolean,
    damage: number,
    postureDamage: number,
}

export type WeaponArchetype = 'sword' | 'axe' | 'hammer' | 'spear' | 'fist' | 'bow'

export type ClassId = 'warrior' | 'rogue' | 'paladin' | 'mage' | 'ranger'

export type LineageId = 'human' | 'elf' | 'dwarf' | 'orc' | 'undead'

export type TraitId = string

export type DungeonState = {
    instanceId: string,
    dungeonId: string,
    phase: number,
    enemiesRemaining: number,
    cleared: boolean,
}

export type BossPhase = {
    index: number,
    healthThreshold: number,
    attackPatterns: { string },
    enrageSeconds: number?,
}

export type SaveResult = {
    success: boolean,
    error: string?,
    timestamp: number,
}

return nil
