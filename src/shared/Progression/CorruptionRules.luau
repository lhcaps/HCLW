--[[
    CorruptionRules — shared corruption state model, band modifiers, and gain/loss rules.
    Corruption is the Abyss Whisper pressure engine: the more you touch forbidden power,
    the stronger you become in some contexts, but the closer you are to the real cost.
]]

export type CorruptionBand = 'clear' | 'tainted' | 'fractured' | 'nightmare'

export type CorruptionModifier = {
    damageOutputMult: number,
    attritionReceivedMult: number,
    deathSeverityMult: number,
    postureStabilityMult: number,
    recoverySpeedMult: number,
    traitAvailabilityBonus: { [string]: number },
    dungeonPressureRate: number,
}

export type CorruptionGainSource =
    | 'trait_activation'
    | 'prolonged_combat'
    | 'low_health_allin'
    | 'corruption_trait_nightmare'
    | 'dirty_reward'
    | 'dangerous_zone'
    | 'manual'

export type CorruptionLossSource =
    | 'safe_extraction'
    | 'purge_rest'
    | 'purge_action'
    | 'human_passive_decay'
    | 'manual'

export type CorruptionSourceEntry = {
    source: string,
    amount: number,
    timestamp: number,
}

local CorruptionRules = {}

local BAND_THRESHOLDS = {
    clear = 0,
    tainted = 25,
    fractured = 55,
    nightmare = 85,
}

local BAND_MODIFIERS: { [string]: CorruptionModifier } = {
    clear = {
        damageOutputMult = 1.0,
        attritionReceivedMult = 1.0,
        deathSeverityMult = 1.0,
        postureStabilityMult = 1.0,
        recoverySpeedMult = 1.0,
        traitAvailabilityBonus = {},
        dungeonPressureRate = 1.0,
    },
    tainted = {
        damageOutputMult = 1.05,
        attritionReceivedMult = 1.1,
        deathSeverityMult = 1.1,
        postureStabilityMult = 1.0,
        recoverySpeedMult = 0.98,
        traitAvailabilityBonus = { night_hunger = 1 },
        dungeonPressureRate = 1.1,
    },
    fractured = {
        damageOutputMult = 1.1,
        attritionReceivedMult = 1.2,
        deathSeverityMult = 1.2,
        postureStabilityMult = 0.95,
        recoverySpeedMult = 0.9,
        traitAvailabilityBonus = { night_hunger = 2, grave_contract = 1 },
        dungeonPressureRate = 1.3,
    },
    nightmare = {
        damageOutputMult = 1.2,
        attritionReceivedMult = 1.35,
        deathSeverityMult = 1.35,
        postureStabilityMult = 0.85,
        recoverySpeedMult = 0.8,
        traitAvailabilityBonus = { night_hunger = 3, grave_contract = 2, ashen_oath = 1 },
        dungeonPressureRate = 1.5,
    },
}

local GAIN_VALUES: { [CorruptionGainSource]: number } = {
    trait_activation = 8,
    prolonged_combat = 2,
    low_health_allin = 5,
    corruption_trait_nightmare = 20,
    dirty_reward = 15,
    dangerous_zone = 8,
    manual = 0,
}

local LOSS_VALUES: { [CorruptionLossSource]: number } = {
    safe_extraction = 10,
    purge_rest = 20,
    purge_action = 25,
    human_passive_decay = 5,
    manual = 0,
}

function CorruptionRules.getBand(value: number): CorruptionBand
    if value >= BAND_THRESHOLDS.nightmare then
        return 'nightmare'
    elseif value >= BAND_THRESHOLDS.fractured then
        return 'fractured'
    elseif value >= BAND_THRESHOLDS.tainted then
        return 'tainted'
    end
    return 'clear'
end

function CorruptionRules.getBandThresholds(): { [CorruptionBand]: number }
    return BAND_THRESHOLDS
end

function CorruptionRules.getBandModifiers(band: CorruptionBand): CorruptionModifier
    return BAND_MODIFIERS[band] :: CorruptionModifier
end

function CorruptionRules.getGainValue(source: CorruptionGainSource): number
    return GAIN_VALUES[source] or 0
end

function CorruptionRules.getLossValue(source: CorruptionLossSource): number
    return LOSS_VALUES[source] or 0
end

function CorruptionRules.isBandTransition(oldBand: CorruptionBand, newBand: CorruptionBand): boolean
    return oldBand ~= newBand
end

function CorruptionRules.getPointsToNextBand(value: number): number
    local band = CorruptionRules.getBand(value)
    local thresholds: { CorruptionBand } = { 'clear', 'tainted', 'fractured', 'nightmare' }
    for i, b in ipairs(thresholds) do
        if b == band and i < #thresholds then
            local next = thresholds[i + 1]
            local threshold = BAND_THRESHOLDS[next]
            return math.max(0, threshold - value)
        end
    end
    return 0
end

function CorruptionRules.getTraitAvailabilityAtBand(band: CorruptionBand): {
    traitId: string,
    requiredBand: CorruptionBand,
}
    local bonuses = BAND_MODIFIERS[band].traitAvailabilityBonus
    local result: { traitId: string, requiredBand: CorruptionBand } = {} :: any
    for traitId, level in pairs(bonuses) do
        local requiredBand: CorruptionBand = 'clear'
        if level >= 3 then
            requiredBand = 'nightmare'
        elseif level >= 2 then
            requiredBand = 'fractured'
        else
            requiredBand = 'tainted'
        end
        table.insert(result, { traitId = traitId, requiredBand = requiredBand })
    end
    return result
end

function CorruptionRules.applyLineageTolerance(baseValue: number, lineageTolerance: number): number
    return baseValue * lineageTolerance
end

function CorruptionRules.applyLineageThresholdShift(value: number, thresholdShift: number): number
    return value - thresholdShift
end

return CorruptionRules
