--[[
    Core enumerations for HCLW.
]]

local Enums = {
    HitResult = {
        None = 'none',
        PerfectParry = 'perfect_parry',
        Parry = 'parry',
        Block = 'block',
        Hit = 'hit_taken',
        Dodged = 'clean_evade',
        GuardBreak = 'guard_break',
        Stagger = 'stagger',
    },

    CharacterState = {
        Alive = 'alive',
        Downed = 'downed',
        DeathPending = 'death_pending',
        Dead = 'dead',
        Archived = 'archived',
        Staggered = 'staggered',
        GuardBroken = 'guard_broken',
    },

    GamePhase = {
        Hub = 'hub',
        Queueing = 'queueing',
        Dungeon = 'dungeon',
        Boss = 'boss',
        Cleared = 'cleared',
        Failed = 'failed',
    },

    QueueState = {
        Waiting = 'waiting',
        Allocating = 'allocating',
        Teleporting = 'teleporting',
        Expired = 'expired',
        Closed = 'closed',
    },

    WeaponArchetype = {
        Sword = 'sword',
        Axe = 'axe',
        Hammer = 'hammer',
        Spear = 'spear',
        Fist = 'fist',
        Bow = 'bow',
    },

    SaveOperation = {
        Save = 'save',
        Load = 'load',
        Flush = 'flush',
        Archive = 'archive',
    },

    CorruptionBand = {
        Calm = 'calm',
        Pressured = 'pressured',
        Volatile = 'volatile',
        Terminal = 'terminal',
    },
}

return Enums
