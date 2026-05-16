--[[
    Central posture matrix for Combat V2.
]]

export type PostureEvent =
    'perfect_parry'
    | 'parry'
    | 'block'
    | 'clean_evade'
    | 'hit_taken'
    | 'stagger'
    | 'guard_break'
    | 'stagger_recovery'

export type PostureResolution = {
    defenderDeltaPercent: number,
    attackerDeltaPercent: number,
    recoveryLock: number,
    resultingState: string,
    logLabel: string,
}

local MATRIX: { [PostureEvent]: PostureResolution } = {
    perfect_parry = {
        defenderDeltaPercent = 0.24,
        attackerDeltaPercent = -0.22,
        recoveryLock = 0.2,
        resultingState = 'pressure_win',
        logLabel = 'perfect_parry',
    },
    parry = {
        defenderDeltaPercent = 0.14,
        attackerDeltaPercent = -0.14,
        recoveryLock = 0.15,
        resultingState = 'pressure_win',
        logLabel = 'parry',
    },
    block = {
        defenderDeltaPercent = -0.12,
        attackerDeltaPercent = -0.02,
        recoveryLock = 0.3,
        resultingState = 'pressure_absorb',
        logLabel = 'block',
    },
    clean_evade = {
        defenderDeltaPercent = 0.08,
        attackerDeltaPercent = 0,
        recoveryLock = 0,
        resultingState = 'reset_tempo',
        logLabel = 'clean_evade',
    },
    hit_taken = {
        defenderDeltaPercent = -0.18,
        attackerDeltaPercent = 0,
        recoveryLock = 0.45,
        resultingState = 'pressure_loss',
        logLabel = 'hit_taken',
    },
    stagger = {
        defenderDeltaPercent = -1,
        attackerDeltaPercent = 0,
        recoveryLock = 0.8,
        resultingState = 'staggered',
        logLabel = 'stagger',
    },
    guard_break = {
        defenderDeltaPercent = -1,
        attackerDeltaPercent = 0,
        recoveryLock = 1.2,
        resultingState = 'guard_break',
        logLabel = 'guard_break',
    },
    stagger_recovery = {
        defenderDeltaPercent = 0.5,
        attackerDeltaPercent = 0,
        recoveryLock = 0,
        resultingState = 'normal',
        logLabel = 'stagger_recovery',
    },
}

local PostureRules = {}

function PostureRules.getMatrix(): { [PostureEvent]: PostureResolution }
    return MATRIX
end

function PostureRules.resolve(
    event: PostureEvent,
    maxPosture: number,
    attackerMaxPosture: number?
): {
    defenderDelta: number,
    attackerDelta: number,
    defenderDeltaPercent: number,
    attackerDeltaPercent: number,
    recoveryLock: number,
    resultingState: string,
    logLabel: string,
}
    local resolution = MATRIX[event]
    local attackerMax = attackerMaxPosture or maxPosture
    return {
        defenderDelta = math.floor(maxPosture * resolution.defenderDeltaPercent),
        attackerDelta = math.floor(attackerMax * resolution.attackerDeltaPercent),
        defenderDeltaPercent = resolution.defenderDeltaPercent,
        attackerDeltaPercent = resolution.attackerDeltaPercent,
        recoveryLock = resolution.recoveryLock,
        resultingState = resolution.resultingState,
        logLabel = resolution.logLabel,
    }
end

return PostureRules
