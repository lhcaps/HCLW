--[[
	Global game configuration.
	DO NOT put runtime state here. Only static or slowly-changing values.
]]

export type GameConfig = {
    -- Version
    version: string,

    -- Server
    serverTickRate: number,
    maxPlayersPerServer: number,

    -- Combat
    baseParryWindowSeconds: number,
    basePostureRecoverySeconds: number,
    baseStaggerDurationSeconds: number,
    comboWindowSeconds: number,

    -- Progression
    experiencePerLevel: { [number]: number },
    traitPointPerLevel: number,

    -- Dungeon
    dungeonInstanceTimeoutSeconds: number,
    bossRespawnSeconds: number,

    -- Save
    autoSaveIntervalSeconds: number,
    sessionLockDurationSeconds: number,
}

local GameConfig: GameConfig = {
    version = '0.1.0-alpha',

    serverTickRate = 60,

    maxPlayersPerServer = 8,

    baseParryWindowSeconds = 0.3,
    basePostureRecoverySeconds = 2.0,
    baseStaggerDurationSeconds = 0.8,
    comboWindowSeconds = 1.5,

    experiencePerLevel = {
        [1] = 0,
        [2] = 100,
        [3] = 250,
        [4] = 500,
        [5] = 850,
        [6] = 1300,
        [7] = 1900,
        [8] = 2700,
        [9] = 3800,
        [10] = 5500,
    },
    traitPointPerLevel = 1,

    dungeonInstanceTimeoutSeconds = 1800,
    bossRespawnSeconds = 300,

    autoSaveIntervalSeconds = 60,
    sessionLockDurationSeconds = 30,
}

return GameConfig
