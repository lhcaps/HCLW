--[[
    Weapon configuration.
    DO NOT put runtime state here.
    All timing in seconds.
]]

export type AttackPhase = 'windup' | 'active' | 'recovery'

export type AttackFrame = {
    phase: AttackPhase,
    startTime: number,
    endTime: number,
    hitFrame: boolean,
    canCancel: boolean,
}

export type WeaponAttackData = {
    totalDuration: number,
    windup: {
        duration: number,
        hitboxActive: boolean,
    },
    active: {
        duration: number,
        hitboxActive: boolean,
        hitFrameStart: number,
        hitFrameEnd: number,
    },
    recovery: {
        duration: number,
        hitboxActive: boolean,
        -- Cancel metadata: when dodge cancel becomes available in recovery
        cancelOpenAt: number, -- seconds into recovery when cancel window opens
        cancelCloseAt: number, -- seconds into recovery when cancel window closes
    },
    cooldown: {
        duration: number,
        canQueueNext: boolean,
    },
    comboWindows: { number },
}

export type DodgeCancelProfile = {
    -- Extra stamina cost for cancel dodge vs normal dodge
    extraStaminaCost: number,
    -- Minimum recovery progress required (0-1)
    minRecoveryProgress: number,
    -- Cooldown penalty (extra seconds added to dodge cooldown after cancel)
    cooldownPenalty: number,
    -- Whether this weapon archetype allows cancel
    allowsCancel: boolean,
}

export type WeaponData = {
    id: string,
    name: string,
    archetype: string,
    weightClass: 'light' | 'medium' | 'heavy' | 'gun',
    enabledInPreAlpha: boolean,
    v2ActionSetId: string,
    baseDamage: number,
    postureDamage: number,
    attackSpeed: number,
    range: number,
    attack: WeaponAttackData,
    heavyAttack: WeaponAttackData,
    -- Dodge cancel profile per archetype
    dodgeCancel: DodgeCancelProfile,
}

local WeaponConfig: { [string]: WeaponData } = {
    -- Sword archetype: fast, balanced
    sword_basic = {
        id = 'sword_basic',
        name = 'Iron Sword',
        archetype = 'sword',
        weightClass = 'light',
        enabledInPreAlpha = true,
        v2ActionSetId = 'vanguard_blade',
        baseDamage = 15,
        postureDamage = 8,
        attackSpeed = 1.0,
        range = 6,

        -- Normal attack: quick slash
        attack = {
            totalDuration = 0.6,
            windup = {
                duration = 0.15,
                hitboxActive = false,
            },
            active = {
                duration = 0.2,
                hitboxActive = true,
                hitFrameStart = 0.02,
                hitFrameEnd = 0.18,
            },
            recovery = {
                duration = 0.25,
                hitboxActive = false,
                cancelOpenAt = 0.10,
                cancelCloseAt = 0.20,
            },
            cooldown = {
                duration = 0.3,
                canQueueNext = true,
            },
            comboWindows = { 0.35, 0.45 },
        },

        heavyAttack = {
            totalDuration = 0.9,
            windup = {
                duration = 0.3,
                hitboxActive = false,
            },
            active = {
                duration = 0.25,
                hitboxActive = true,
                hitFrameStart = 0.05,
                hitFrameEnd = 0.22,
            },
            recovery = {
                duration = 0.35,
                hitboxActive = false,
                cancelOpenAt = 0.14,
                cancelCloseAt = 0.28,
            },
            cooldown = {
                duration = 0.5,
                canQueueNext = true,
            },
            comboWindows = { 0.5, 0.65 },
        },

        dodgeCancel = {
            extraStaminaCost = 0,
            minRecoveryProgress = 0.40,
            cooldownPenalty = 0,
            allowsCancel = true,
        },
    },

    -- Greatsword: slow, heavy hits
    sword_heavy = {
        id = 'sword_heavy',
        name = 'Greatsword',
        archetype = 'sword',
        weightClass = 'heavy',
        enabledInPreAlpha = false,
        v2ActionSetId = 'legacy_heavy_sword',
        baseDamage = 28,
        postureDamage = 18,
        attackSpeed = 0.7,
        range = 7,

        -- Normal attack: heavy overhead swing
        attack = {
            totalDuration = 0.8,
            windup = {
                duration = 0.25,
                hitboxActive = false,
            },
            active = {
                duration = 0.3,
                hitboxActive = true,
                hitFrameStart = 0.03,
                hitFrameEnd = 0.27,
            },
            recovery = {
                duration = 0.25,
                hitboxActive = false,
                cancelOpenAt = 0.125,
                cancelCloseAt = 0.20,
            },
            cooldown = {
                duration = 0.4,
                canQueueNext = true,
            },
            comboWindows = { 0.45, 0.6 },
        },

        heavyAttack = {
            totalDuration = 1.2,
            windup = {
                duration = 0.45,
                hitboxActive = false,
            },
            active = {
                duration = 0.35,
                hitboxActive = true,
                hitFrameStart = 0.05,
                hitFrameEnd = 0.32,
            },
            recovery = {
                duration = 0.4,
                hitboxActive = false,
                cancelOpenAt = 0.20,
                cancelCloseAt = 0.32,
            },
            cooldown = {
                duration = 0.7,
                canQueueNext = true,
            },
            comboWindows = { 0.7, 0.9 },
        },

        dodgeCancel = {
            extraStaminaCost = 6,
            minRecoveryProgress = 0.50,
            cooldownPenalty = 0.15,
            allowsCancel = true,
        },
    },

    -- Axe archetype: medium speed, high posture
    axe_basic = {
        id = 'axe_basic',
        name = 'Iron Axe',
        archetype = 'axe',
        weightClass = 'medium',
        enabledInPreAlpha = true,
        v2ActionSetId = 'execution_axe',
        baseDamage = 20,
        postureDamage = 14,
        attackSpeed = 0.85,
        range = 5,

        attack = {
            totalDuration = 0.7,
            windup = {
                duration = 0.2,
                hitboxActive = false,
            },
            active = {
                duration = 0.25,
                hitboxActive = true,
                hitFrameStart = 0.03,
                hitFrameEnd = 0.22,
            },
            recovery = {
                duration = 0.25,
                hitboxActive = false,
                cancelOpenAt = 0.11,
                cancelCloseAt = 0.20,
            },
            cooldown = {
                duration = 0.35,
                canQueueNext = true,
            },
            comboWindows = { 0.4, 0.55 },
        },

        heavyAttack = {
            totalDuration = 1.0,
            windup = {
                duration = 0.35,
                hitboxActive = false,
            },
            active = {
                duration = 0.3,
                hitboxActive = true,
                hitFrameStart = 0.05,
                hitFrameEnd = 0.27,
            },
            recovery = {
                duration = 0.35,
                hitboxActive = false,
                cancelOpenAt = 0.16,
                cancelCloseAt = 0.28,
            },
            cooldown = {
                duration = 0.55,
                canQueueNext = true,
            },
            comboWindows = { 0.6, 0.8 },
        },

        dodgeCancel = {
            extraStaminaCost = 4,
            minRecoveryProgress = 0.45,
            cooldownPenalty = 0.10,
            allowsCancel = true,
        },
    },

    -- Fist archetype: very fast, low damage
    fist_basic = {
        id = 'fist_basic',
        name = 'Iron Fists',
        archetype = 'fist',
        weightClass = 'light',
        enabledInPreAlpha = false,
        v2ActionSetId = 'legacy_fists',
        baseDamage = 10,
        postureDamage = 5,
        attackSpeed = 1.4,
        range = 3,

        attack = {
            totalDuration = 0.4,
            windup = {
                duration = 0.08,
                hitboxActive = false,
            },
            active = {
                duration = 0.12,
                hitboxActive = true,
                hitFrameStart = 0.01,
                hitFrameEnd = 0.1,
            },
            recovery = {
                duration = 0.2,
                hitboxActive = false,
                cancelOpenAt = 0.06,
                cancelCloseAt = 0.16,
            },
            cooldown = {
                duration = 0.15,
                canQueueNext = true,
            },
            comboWindows = { 0.2, 0.28 },
        },

        heavyAttack = {
            totalDuration = 0.55,
            windup = {
                duration = 0.12,
                hitboxActive = false,
            },
            active = {
                duration = 0.18,
                hitboxActive = true,
                hitFrameStart = 0.02,
                hitFrameEnd = 0.15,
            },
            recovery = {
                duration = 0.25,
                hitboxActive = false,
                cancelOpenAt = 0.08,
                cancelCloseAt = 0.20,
            },
            cooldown = {
                duration = 0.25,
                canQueueNext = true,
            },
            comboWindows = { 0.3, 0.4 },
        },

        dodgeCancel = {
            extraStaminaCost = 0,
            minRecoveryProgress = 0.30,
            cooldownPenalty = 0,
            allowsCancel = true,
        },
    },
}

return WeaponConfig
