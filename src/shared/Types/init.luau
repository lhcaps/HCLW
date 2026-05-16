--[[
    High-level shared types.
]]

export type PlayerData = {
    sessionId: string,
    characterId: string,
    lastSaved: number,
    level: number,
    experience: number,
    lineageId: string,
    classId: string,
    weaponId: string,
    vitality: number,
    armor: number,
    attackPower: number,
    posture: number,
    corruption: number,
    inventory: { [string]: number },
}

export type CharacterState = {
    health: number,
    maxHealth: number,
    posture: number,
    maxPosture: number,
    staggered: boolean,
    guardBroken: boolean,
    dead: boolean,
}

export type CombatHitResult = {
    parried: boolean,
    blocked: boolean,
    crit: boolean,
    damage: number,
    postureDamage: number,
    correlationId: string?,
}

export type WeaponArchetype = 'sword' | 'axe' | 'hammer' | 'spear' | 'fist' | 'bow'

export type ClassId = 'vanguard' | 'duelist' | 'arcanist' | 'warrior' | 'rogue' | 'paladin'

export type LineageId = 'human' | 'beastborn' | 'abyssal' | 'elf' | 'dwarf'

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
