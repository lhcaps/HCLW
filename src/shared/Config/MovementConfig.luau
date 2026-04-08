--[[
    MovementConfig - Dodge and movement system configuration.
    All timing in seconds.
]]

export type DodgeData = {
    -- Timing phases
    startup: number,
    iFrameWindow: number,
    travel: number,
    recovery: number,
    cooldown: number,

    -- Stamina cost
    staminaCost: number,
    -- Heavy weapon dodge costs more
    staminaCostHeavy: number,

    -- Cancel windows (% of recovery phase)
    recoveryCancelOpenPercent: number,
    -- Parry recovery -> dodge cancel opens at
    parryRecoveryCancelOpenPercent: number,

    -- Movement
    distance: number,
    height: number,
}

export type MovementConfig = {
    -- Dodge settings
    dodge: DodgeData,

    -- General movement
    walkSpeed: number,
    sprintSpeed: number,
    strafeSpeed: number,

    -- Sprint
    sprintStaminaCostPerSecond: number,
    sprintMinStaminaPercent: number,

    -- Land recovery
    landRecoveryDuration: number,
}

local MovementConfig: MovementConfig = {
    dodge = {
        -- Timing (light weapon baseline)
        startup = 0.05,
        iFrameWindow = 0.12,
        travel = 0.21,
        recovery = 0.19,
        cooldown = 0.50,

        -- Stamina costs
        staminaCost = 18,
        staminaCostHeavy = 24,

        -- Cancel windows
        recoveryCancelOpenPercent = 0.40, -- Opens at 40% of recovery
        parryRecoveryCancelOpenPercent = 0.50, -- Opens at 50% of parry recovery

        -- Movement distance
        distance = 6,
        height = 2,
    },

    -- General movement speeds
    walkSpeed = 16,
    sprintSpeed = 22,
    strafeSpeed = 12,

    -- Sprint settings
    sprintStaminaCostPerSecond = 8,
    sprintMinStaminaPercent = 0.20, -- Need at least 20% stamina to sprint

    -- Land recovery
    landRecoveryDuration = 0.15,
}

return MovementConfig
