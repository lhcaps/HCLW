--[[
    Locked pre-alpha dungeon definitions and run manifest schema.
    Fantasy hook: "Liệt Cảnh Chuông Câm" — the world tests if you can read the rhythm of death.
]]

local DungeonDefinitions = {}

export type DungeonEncounterId = string
export type BossId = string

export type RewardTier = 'extraction_only' | 'elite_cleared' | 'boss_cleared'

export type DungeonDefinition = {
    id: string,
    name: string,
    nameKey: string,
    fantasy: string,
    durationMinutes: number,
    maxPartySize: number,
    minPartySize: number,
    eliteEncounterId: DungeonEncounterId,
    bossId: BossId,
    rewards: DungeonRewards,
    corruptionRules: DungeonCorruptionRules,
    pacingBeats: { PacingBeat },
}

export type DungeonRewards = {
    extractionOnly: RewardSet,
    eliteCleared: RewardSet,
    bossCleared: RewardSet,
}

export type RewardSet = {
    chronicleWeight: number,
    traitMaterial: number,
    techniqueFragment: number,
    corruptionModifier: number,
}

export type DungeonCorruptionRules = {
    entryCorruptionBoost: number,
    eliteClearReduction: number,
    bossClearReduction: number,
    extractionSafeReduction: number,
}

export type PacingBeat = {
    phase: string,
    beatType: 'calm' | 'test' | 'elite' | 'decision' | 'final',
    description: string,
    expectedDurationSeconds: number?,
}

export type RunManifest = {
    manifestId: string,
    instanceId: string,
    dungeonId: string,
    sliceId: string,
    runSeed: number,
    players: { RunPlayerState },
    startedAt: number,
    endedAt: number?,
    versionHash: string,
    phase: RunPhase,
    outcome: RunOutcome?,
}

export type RunPlayerState = {
    playerId: string,
    characterId: string,
    classId: string,
    lineageId: string,
    traitIds: { string },
    weaponId: string?,
    corruptionEntry: number,
    corruptionExit: number?,
    state: RunPlayerPhase,
    enteredAt: number,
    exitedAt: number?,
}

export type RunPlayerPhase = 'in_run' | 'extracted' | 'dead' | 'disconnected'

export type RunPhase =
    'warmup'
    | 'in_run'
    | 'elite_active'
    | 'elite_cleared'
    | 'extraction_open'
    | 'boss_open'
    | 'boss_cleared'
    | 'reward_resolve'
    | 'archived'

export type RunOutcome = 'cleared' | 'wiped' | 'extracted' | 'partial'

export type EliteDefinition = {
    id: DungeonEncounterId,
    name: string,
    nameKey: string,
    fantasy: string,
    lesson: string,
    mechanics: { EliteMechanic },
    rewards: RewardSet,
}

export type EliteMechanic = {
    type: string,
    description: string,
    lessonTag: string,
}

export type BossDefinition = {
    id: BossId,
    name: string,
    nameKey: string,
    fantasy: string,
    phases: { BossPhase },
}

export type BossPhase = {
    index: number,
    healthThreshold: number,
    lesson: string,
    movesetTag: string,
    mechanics: { string },
}

--============================================
--  Liệt Cảnh Chuông Câm  (Silent Bell Trial)
--============================================

DungeonDefinitions.silent_bell_trial = {
    id = 'silent_bell_trial',
    name = 'Liệt Cảnh Chuông Câm',
    nameKey = 'dungeon_silent_bell_trial',
    fantasy = 'Một rạn nứt dựng quanh dấu tích của vị Đăng Phong Giả đầu tiên. Đi sâu vào đây là bị ép học: parry đúng nhịp, đọc delayed attack, quản stamina/posture thay vì panic dodge.',
    durationMinutes = 35,
    maxPartySize = 4,
    minPartySize = 1,
    eliteEncounterId = 'broken_bell_guardian',
    bossId = 'silent_verdict_judge',
    rewards = {
        extractionOnly = {
            chronicleWeight = 1,
            traitMaterial = 0,
            techniqueFragment = 1,
            corruptionModifier = 4,
        },
        eliteCleared = {
            chronicleWeight = 3,
            traitMaterial = 1,
            techniqueFragment = 2,
            corruptionModifier = -4,
        },
        bossCleared = {
            chronicleWeight = 7,
            traitMaterial = 2,
            techniqueFragment = 4,
            corruptionModifier = -8,
        },
    },
    corruptionRules = {
        entryCorruptionBoost = 6,
        eliteClearReduction = -4,
        bossClearReduction = -8,
        extractionSafeReduction = -2,
    },
    pacingBeats = {
        {
            phase = 'warmup',
            beatType = 'calm',
            description = 'Entry chamber — atmosphere, corruption baseline read',
            expectedDurationSeconds = 30,
        },
        {
            phase = 'in_run',
            beatType = 'test',
            description = 'Pressure corridor — discipline test, not spam',
            expectedDurationSeconds = 120,
        },
        {
            phase = 'elite_active',
            beatType = 'elite',
            description = 'Elite arena — first real pedagogical fight',
            expectedDurationSeconds = 180,
        },
        {
            phase = 'extraction_open',
            beatType = 'decision',
            description = 'Extraction fork — safe exit or deeper corruption pressure',
            expectedDurationSeconds = 60,
        },
        {
            phase = 'boss_open',
            beatType = 'final',
            description = 'Boss gate — final proof',
            expectedDurationSeconds = 300,
        },
    },
} :: DungeonDefinition

DungeonDefinitions.tutorial_depths = {
    id = 'tutorial_depths',
    name = 'Tutorial Depths',
    nameKey = 'dungeon_tutorial_depths',
    fantasy = 'The awakening — a novice trial carved into stone.',
    durationMinutes = 30,
    maxPartySize = 4,
    minPartySize = 1,
    eliteEncounterId = 'gatekeeper',
    bossId = 'warden_of_ash',
    rewards = {
        extractionOnly = {
            chronicleWeight = 0,
            traitMaterial = 0,
            techniqueFragment = 1,
            corruptionModifier = 2,
        },
        eliteCleared = {
            chronicleWeight = 1,
            traitMaterial = 0,
            techniqueFragment = 2,
            corruptionModifier = -2,
        },
        bossCleared = {
            chronicleWeight = 3,
            traitMaterial = 1,
            techniqueFragment = 3,
            corruptionModifier = -4,
        },
    },
    corruptionRules = {
        entryCorruptionBoost = 3,
        eliteClearReduction = -2,
        bossClearReduction = -4,
        extractionSafeReduction = -1,
    },
    pacingBeats = {
        {
            phase = 'warmup',
            beatType = 'calm',
            description = 'Entry',
            expectedDurationSeconds = 15,
        },
        {
            phase = 'in_run',
            beatType = 'test',
            description = 'Corridor',
            expectedDurationSeconds = 60,
        },
        {
            phase = 'elite_active',
            beatType = 'elite',
            description = 'Elite',
            expectedDurationSeconds = 90,
        },
        {
            phase = 'extraction_open',
            beatType = 'decision',
            description = 'Choice',
            expectedDurationSeconds = 30,
        },
        {
            phase = 'boss_open',
            beatType = 'final',
            description = 'Boss',
            expectedDurationSeconds = 180,
        },
    },
} :: DungeonDefinition

--============================================
--  Elite encounters
--============================================

DungeonDefinitions.elites = {
    broken_bell_guardian = {
        id = 'broken_bell_guardian',
        name = 'Giám Chuông Gãy',
        nameKey = 'elite_broken_bell_guardian',
        fantasy = 'Kiếp Ảnh của một kẻ giữ lối lên tháp chuông, chiến đấu bằng nhịp nặng, delay và pressure. Sai parry sớm là chết. Dodge panic là mất stamina. Block vô thời hạn là tự thua pressure war.',
        lesson = 'Learn rhythm, punish greed, manage stamina over panic.',
        mechanics = {
            {
                type = 'rhythm_chain',
                description = '3-hit chain with varying cadence — teaches parry timing',
                lessonTag = 'parry_true_tempo',
            },
            {
                type = 'delayed_overhead',
                description = 'Long-delay overhead bait to punish early parry reads',
                lessonTag = 'read_delayed_commitment',
            },
            {
                type = 'shove_guard_tax',
                description = 'Shove to punish turtle/block spam',
                lessonTag = 'stamina_management',
            },
            {
                type = 'greed_punish',
                description = 'Punish re-engage immediately after boss recovery',
                lessonTag = 'greed_consequence',
            },
        },
        rewards = {
            chronicleWeight = 3,
            traitMaterial = 1,
            techniqueFragment = 2,
            corruptionModifier = -4,
        },
    } :: EliteDefinition,

    gatekeeper = {
        id = 'gatekeeper',
        name = 'Gatekeeper',
        nameKey = 'elite_gatekeeper',
        fantasy = 'A tutorial sentinel that tests basic guard and parry rhythm.',
        lesson = 'Basic combat rhythm and stamina discipline.',
        mechanics = {
            { type = 'basic_chain', description = 'Simple 2-hit chain', lessonTag = 'basic_guard' },
            { type = 'parry_opener', description = 'Punishes whiff', lessonTag = 'parry_basics' },
        },
        rewards = {
            chronicleWeight = 1,
            traitMaterial = 0,
            techniqueFragment = 2,
            corruptionModifier = -2,
        },
    } :: EliteDefinition,
}

--============================================
--  Boss encounters
--============================================

DungeonDefinitions.bosses = {
    silent_verdict_judge = {
        id = 'silent_verdict_judge',
        name = 'Phán Quan Chuông Câm',
        nameKey = 'boss_silent_verdict_judge',
        fantasy = 'Kiếp Ảnh vỡ đôi của vị Đăng Phong Giả đầu tiên, kẻ chỉ công nhận những ai thật sự nhìn thấy nhịp của chiến đấu. Phase 1 kiểm kỷ luật. Phase 2 kiểm greed và composure.',
        phases = {
            {
                index = 1,
                healthThreshold = 0.55,
                lesson = 'parry_true_tempo',
                movesetTag = 'stone_verdict',
                mechanics = { 'rhythm_3hit', 'heavy_punish_block', 'thrust_delay' },
            } :: BossPhase,
            {
                index = 2,
                healthThreshold = 0.0,
                lesson = 'read_delayed_commitment',
                movesetTag = 'broken_chronicle',
                mechanics = { 'delayed_feint_cadence', 'corruption_pulse', 'fake_opening' },
            } :: BossPhase,
        },
    } :: BossDefinition,

    warden_of_ash = {
        id = 'warden_of_ash',
        name = 'Warden of Ash',
        nameKey = 'boss_warden_of_ash',
        fantasy = 'A stone sentinel that tests the basics before the real trial.',
        phases = {
            {
                index = 1,
                healthThreshold = 0.55,
                lesson = 'parry_true_tempo',
                movesetTag = 'stone_verdict',
                mechanics = { 'basic_chain', 'guard_punish' },
            } :: BossPhase,
            {
                index = 2,
                healthThreshold = 0.0,
                lesson = 'read_delayed_commitment',
                movesetTag = 'broken_chronicle',
                mechanics = { 'delayed_attack', 'stamina_drain' },
            } :: BossPhase,
        },
    } :: BossDefinition,
}

--============================================
--  Lookup helpers
--============================================

function DungeonDefinitions.getDungeon(id: string): DungeonDefinition?
    return (DungeonDefinitions :: any)[id]
end

function DungeonDefinitions.getElite(id: DungeonEncounterId): EliteDefinition?
    return (DungeonDefinitions.elites :: any)[id]
end

function DungeonDefinitions.getBoss(id: BossId): BossDefinition?
    return (DungeonDefinitions.bosses :: any)[id]
end

function DungeonDefinitions.getRewardSet(dungeonId: string, outcome: RewardTier): RewardSet?
    local dungeon = DungeonDefinitions.getDungeon(dungeonId)
    if not dungeon then
        return nil
    end
    if outcome == 'extraction_only' then
        return dungeon.rewards.extractionOnly
    elseif outcome == 'elite_cleared' then
        return dungeon.rewards.eliteCleared
    elseif outcome == 'boss_cleared' then
        return dungeon.rewards.bossCleared
    end
    return nil
end

return DungeonDefinitions
