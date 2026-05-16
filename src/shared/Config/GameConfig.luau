--[[
    Global game configuration.
    Static values only.
]]

export type GameConfig = {
    version: string,
    serverTickRate: number,
    maxPlayersPerServer: number,
    autoSaveIntervalSeconds: number,
    sessionLockDurationSeconds: number,
    deathEscrowGraceSeconds: number,
    queueTicketTimeoutSeconds: number,
    dungeonInstanceTimeoutSeconds: number,
    bossRespawnSeconds: number,
    corruptionBands: {
        calm: number,
        pressured: number,
        volatile: number,
        terminal: number,
    },
    debug: {
        telemetryVerbose: boolean,
        movementDebugPanelEnabled: boolean,
        proceduralCombatPresentationEnabled: boolean,
        studioDevPanelEnabled: boolean,
        devHarness: {
            autoRunInStudio: boolean,
            spawnWorkspaceDummies: boolean,
        },
    },
}

local GameConfig: GameConfig = {
    version = '0.2.0-prealpha-blueprint',
    serverTickRate = 60,
    maxPlayersPerServer = 8,
    autoSaveIntervalSeconds = 60,
    sessionLockDurationSeconds = 30,
    deathEscrowGraceSeconds = 20,
    queueTicketTimeoutSeconds = 45,
    dungeonInstanceTimeoutSeconds = 1800,
    bossRespawnSeconds = 300,
    corruptionBands = {
        calm = 0,
        pressured = 25,
        volatile = 55,
        terminal = 85,
    },
    debug = {
        telemetryVerbose = false,
        movementDebugPanelEnabled = true,
        proceduralCombatPresentationEnabled = true,
        studioDevPanelEnabled = true,
        devHarness = {
            autoRunInStudio = false,
            spawnWorkspaceDummies = true,
        },
    },
}

return GameConfig
