--[[
    CombatConfig - Defensive systems configuration.
    Parry, Block, Posture, Stagger, Guard Break.
    All timing in seconds.
]]

export type ParryData = {
    -- Startup: time before parry window opens
    startup: number,
    -- Active: the actual parry window
    activeWindow: number,
    -- Recovery: time after parry attempt
    recovery: number,
    -- Total duration
    totalDuration: number,
    -- Posture bonus on successful parry
    postureRefund: number,
    -- Posture penalty on whiffed parry
    posturePenalty: number,
}

export type BlockData = {
    -- Startup before block is active
    startup: number,
    -- Active block window
    activeWindow: number,
    -- Recovery when releasing block
    releaseRecovery: number,
    -- Block stance movement speed multiplier
    movementSpeedMult: number,
    -- Stamina cost per block tick
    staminaCostPerTick: number,
    -- Block stance damage reduction
    damageReduction: number,
    -- Max posture from blocking
    maxPosture: number,
}

export type StaggerData = {
    -- Duration of stagger from posture break
    duration: number,
    -- Cannot act during stagger
    canAct: boolean,
    -- Recovery speed multiplier during stagger
    postureRecoveryMult: number,
}

export type GuardBreakData = {
    -- Threshold: posture damage to trigger guard break
    threshold: number,
    -- Duration of guard break
    duration: number,
    -- Can act during guard break
    canAct: boolean,
}

export type StaminaData = {
    -- Maximum stamina pool
    maxStamina: number,
    -- Stamina regeneration per second
    regenRate: number,
    -- Regen delay after using stamina
    regenDelay: number,
    -- Stamina cost for parry
    parryCost: number,
    -- Stamina cost for block (per second)
    blockCostPerSecond: number,
}

export type TempoData = {
    maxTempo: number,
    regenMinMultiplier: number,
    regenMaxMultiplier: number,
    regenDelayMaxMultiplier: number,
    regenDelayMinMultiplier: number,
    lightHitGain: number,
    flourishGain: number,
    defensiveGain: number,
    movementGain: number,
    ventCost: number,
    ventStaminaRestore: number,
    ventPostureFloorPercent: number,
}

export type AerialData = {
    attackForwardVelocity: number,
    downslamForwardVelocity: number,
    downslamDownwardVelocity: number,
}

-- States that block dodge cancel initiation
export type DodgeCancelBlockList = {
    -- Block cancel from attack active frame
    attackActive: boolean,
    -- Block cancel from guard break
    guardBroken: boolean,
    -- Block cancel from hard stagger
    hardStunned: boolean,
    -- Block cancel from dodge recovery
    dodgeRecovery: boolean,
    -- Block cancel from dodge cooldown
    dodgeCooldown: boolean,
}

export type DodgeCancelConfig = {
    -- Stamina cost to cancel parry recovery into dodge
    parryRecoveryCancelStamina: number,
    -- Stamina cost to cancel block release into dodge
    blockReleaseCancelStamina: number,
    -- Minimum cooldown remaining to block cancel (gate for spam)
    minCooldownRemaining: number,
    -- Which states block dodge cancel
    blocks: DodgeCancelBlockList,
}

export type CombatConfig = {
    parry: ParryData,
    block: BlockData,
    stagger: StaggerData,
    guardBreak: GuardBreakData,
    stamina: StaminaData,
    tempo: TempoData,
    aerial: AerialData,
    dodgeCancel: DodgeCancelConfig,
}

local CombatConfig: CombatConfig = {
    -- Parry configuration
    parry = {
        -- Timing
        startup = 0.08,
        activeWindow = 0.12,
        recovery = 0.15,
        totalDuration = 0.35,

        -- Posture economics
        postureRefund = 0.3,
        posturePenalty = 0.15,
    },

    -- Block configuration
    block = {
        -- Timing
        startup = 0.05,
        activeWindow = 999999, -- Hold-based, effectively infinite
        releaseRecovery = 0.12,

        -- Movement while blocking
        movementSpeedMult = 0.6,

        -- Stamina
        staminaCostPerTick = 2.0, -- Per second

        -- Defense
        damageReduction = 0.65,
        maxPosture = 100,
    },

    -- Stagger configuration (from posture break)
    stagger = {
        duration = 0.8,
        canAct = false,
        postureRecoveryMult = 0.5,
    },

    -- Guard break configuration
    guardBreak = {
        threshold = 100,
        duration = 1.2,
        canAct = false,
    },

    -- Stamina configuration
    stamina = {
        maxStamina = 100,
        regenRate = 15,
        regenDelay = 1.2,

        -- Costs
        parryCost = 12,
        blockCostPerSecond = 2.0,
    },

    tempo = {
        maxTempo = 100,
        regenMinMultiplier = 0.4,
        regenMaxMultiplier = 1.85,
        regenDelayMaxMultiplier = 1.45,
        regenDelayMinMultiplier = 0.65,
        lightHitGain = 8,
        flourishGain = 16,
        defensiveGain = 12,
        movementGain = 5,
        ventCost = 60,
        ventStaminaRestore = 45,
        ventPostureFloorPercent = 0.45,
    },

    aerial = {
        attackForwardVelocity = 18,
        downslamForwardVelocity = 10,
        downslamDownwardVelocity = 52,
    },

    -- Dodge cancel configuration
    dodgeCancel = {
        -- Cost to cancel parry recovery into dodge
        parryRecoveryCancelStamina = 8,
        -- Cost to cancel block release into dodge
        blockReleaseCancelStamina = 12,

        -- Cooldown gate: minimum cooldown remaining to block cancel attempt (prevents spam)
        minCooldownRemaining = 0.05,

        -- States that block dodge cancel entirely
        blocks = {
            attackActive = true, -- CANNOT cancel during hit frame
            guardBroken = true, -- CANNOT cancel during guard break
            hardStunned = true, -- CANNOT cancel during stagger
            dodgeRecovery = true, -- CANNOT cancel during own dodge recovery
            dodgeCooldown = true, -- CANNOT cancel during own dodge cooldown
        },
    },
}

return CombatConfig
