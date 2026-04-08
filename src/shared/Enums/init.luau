--[[
	Core enumerations for HCLW.
	Use these for all type-safe comparisons.
]]

local Enums = {
    -- Combat outcomes
    HitResult = {
        None = 'none',
        Hit = 'hit',
        Parried = 'parried',
        Blocked = 'blocked',
        Missed = 'missed',
        Dodged = 'dodged',
    },

    -- Character states
    CharacterState = {
        Alive = 'alive',
        Dead = 'dead',
        Staggered = 'staggered',
        Parried = 'parried',
    },

    -- Game phases
    GamePhase = {
        Hub = 'hub',
        Queueing = 'queueing',
        Dungeon = 'dungeon',
        Boss = 'boss',
        Cleared = 'cleared',
        Failed = 'failed',
    },

    -- Weapon archetypes
    WeaponArchetype = {
        Sword = 'sword',
        Axe = 'axe',
        Hammer = 'hammer',
        Spear = 'spear',
        Fist = 'fist',
        Bow = 'bow',
    },

    -- Damage types
    DamageType = {
        Physical = 'physical',
        Magic = 'magic',
        True = 'true',
    },

    -- Save operations
    SaveOperation = {
        Save = 'save',
        Load = 'load',
        Delete = 'delete',
    },
}

return Enums
