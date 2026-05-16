--[[
    CorruptionService — authoritative corruption state, gain/loss rules, and modifier provider.
    Tracks the Abyss Whisper pressure meter per character.
]]

local LineageConfig
local CorruptionRules
local TelemetryService

if script then
    LineageConfig = require(script.Parent.Parent.Parent.Shared.Config.LineageConfig)
    CorruptionRules = require(script.Parent.Parent.Parent.Shared.Progression.CorruptionRules)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
else
    LineageConfig = require('../../shared/Config/LineageConfig')
    CorruptionRules = require('../../shared/Progression/CorruptionRules')
    TelemetryService = require('../Services/TelemetryService')
end

local CorruptionService = {}

export type CorruptionState = {
    value: number,
    band: string,
    sources: { [string]: number },
    trend: 'rising' | 'stable' | 'falling',
    lastChangeAt: number,
    lastChangeReason: string,
}

local states: { [string]: CorruptionState } = {}
local gainRateLimits: { [string]: number } = {}

local MIN_GAIN_INTERVAL = 5

function CorruptionService.getState(characterId: string): CorruptionState
    if not states[characterId] then
        states[characterId] = {
            value = 0,
            band = 'clear',
            sources = {},
            trend = 'stable',
            lastChangeAt = 0,
            lastChangeReason = 'init',
        }
    end
    return states[characterId]
end

function CorruptionService.getValue(characterId: string): number
    return CorruptionService.getState(characterId).value
end

function CorruptionService.getBand(characterId: string): string
    local state = CorruptionService.getState(characterId)
    return CorruptionRules.getBand(state.value)
end

function CorruptionService.getModifiers(characterId: string): {
    damageMult: number,
    attritionReceivedMult: number,
    deathSeverityMult: number,
}
    local band: CorruptionRules.CorruptionBand = CorruptionService.getBand(characterId) :: any
    local modifiers = CorruptionRules.getBandModifiers(band)
    return {
        damageMult = modifiers.damageOutputMult,
        attritionReceivedMult = modifiers.attritionReceivedMult,
        deathSeverityMult = modifiers.deathSeverityMult,
    }
end

function CorruptionService.gain(
    characterId: string,
    amount: number,
    source: string,
    lineageId: string?
): CorruptionState
    local now = os.clock()
    local state = CorruptionService.getState(characterId)

    if gainRateLimits[characterId] and now - gainRateLimits[characterId] < MIN_GAIN_INTERVAL then
        return state
    end
    gainRateLimits[characterId] = now

    local lineage = lineageId and LineageConfig[lineageId]
    local tolerance = lineage
            and (lineage :: any).corruptionBehavior
            and (lineage :: any).corruptionBehavior.tolerance
        or 1

    local actualGain = amount * tolerance
    local oldBand = state.band
    local nextValue = math.clamp(state.value + actualGain, 0, 100)
    local nextBand = CorruptionRules.getBand(nextValue)

    state.value = nextValue
    state.band = nextBand
    state.trend = 'rising'
    state.lastChangeAt = now
    state.lastChangeReason = source
    state.sources[source] = (state.sources[source] or 0) + actualGain

    if CorruptionRules.isBandTransition(oldBand :: any, nextBand) then
        CorruptionService.onBandTransition(characterId, oldBand, nextBand)
    end

    TelemetryService.emit('corruption_gain', {
        characterId = characterId,
        delta = actualGain,
        source = source,
        value = nextValue,
        band = nextBand,
        lineageId = lineageId,
    })

    return state
end

function CorruptionService.lose(
    characterId: string,
    amount: number,
    source: string
): CorruptionState
    local state = CorruptionService.getState(characterId)
    local oldBand = state.band
    local nextValue = math.clamp(state.value - amount, 0, 100)
    local nextBand = CorruptionRules.getBand(nextValue)

    state.value = nextValue
    state.band = nextBand
    state.trend = 'falling'
    state.lastChangeAt = os.clock()
    state.lastChangeReason = source
    state.sources[source] = math.max(0, (state.sources[source] or 0) - amount)

    TelemetryService.emit('corruption_loss', {
        characterId = characterId,
        delta = -amount,
        source = source,
        value = nextValue,
        band = nextBand,
    })

    if CorruptionRules.isBandTransition(oldBand :: any, nextBand) then
        CorruptionService.onBandTransition(characterId, oldBand, nextBand)
    end

    return state
end

function CorruptionService.purge(characterId: string, source: string): CorruptionState
    local state = CorruptionService.getState(characterId)
    local oldValue = state.value
    local oldBand = state.band

    state.value = 0
    state.band = 'clear'
    state.trend = 'falling'
    state.lastChangeAt = os.clock()
    state.lastChangeReason = source
    table.clear(state.sources)

    TelemetryService.emit('corruption_loss', {
        characterId = characterId,
        delta = -oldValue,
        source = source,
        value = 0,
        band = 'clear',
    })

    if oldBand ~= 'clear' then
        CorruptionService.onBandTransition(characterId, oldBand, 'clear')
    end

    return state
end

function CorruptionService.onBandTransition(characterId: string, oldBand: string, newBand: string)
    TelemetryService.emit('corruption_band_change', {
        characterId = characterId,
        oldBand = oldBand,
        newBand = newBand,
        value = CorruptionService.getValue(characterId),
    })
end

function CorruptionService.getDeathSeverityContext(characterId: string): {
    band: string,
    value: number,
    severityMult: number,
    sources: { [string]: number },
}
    local state = CorruptionService.getState(characterId)
    local band: CorruptionRules.CorruptionBand = state.band :: any
    local modifiers = CorruptionRules.getBandModifiers(band)
    return {
        band = state.band,
        value = state.value,
        severityMult = modifiers.deathSeverityMult,
        sources = state.sources,
    }
end

function CorruptionService.getHudPayload(characterId: string): {
    value: number,
    band: string,
    bandNameLocalized: string,
    trend: string,
    trendSecondsRemaining: number,
    activeModifiers: { [string]: string },
    thresholdWarnings: { [string]: string? },
}
    local state = CorruptionService.getState(characterId)
    local band: CorruptionRules.CorruptionBand = state.band :: any
    local modifiers = CorruptionRules.getBandModifiers(band)
    local pointsToNext = CorruptionRules.getPointsToNextBand(state.value)

    local bandNames: { [string]: string } = {
        clear = 'Clear',
        tainted = 'Tainted',
        fractured = 'Fractured',
        nightmare = 'Nightmare',
    }

    local activeModifiers: { [string]: string } = {}
    if modifiers.damageOutputMult > 1 then
        activeModifiers.damageOutput =
            `+{math.floor((modifiers.damageOutputMult - 1) * 100)}% damage`
    end
    if modifiers.attritionReceivedMult > 1 then
        activeModifiers.attritionRisk =
            `Attrition risk: +{math.floor((modifiers.attritionReceivedMult - 1) * 100)}%`
    end

    local warnings: { [string]: string? } = {}
    if pointsToNext > 0 and pointsToNext <= 10 then
        warnings.nextBand = `{pointsToNext} points to {bandNames[CorruptionRules.getBand(
            state.value + pointsToNext
        )] or 'max'}`
    end
    if state.band == 'nightmare' then
        warnings.dangerWarning = 'Death severity: CRITICAL'
    end

    return {
        value = state.value,
        band = state.band,
        bandNameLocalized = bandNames[state.band] or 'Unknown',
        trend = state.trend,
        trendSecondsRemaining = math.max(0, 60 - (os.clock() - state.lastChangeAt)),
        activeModifiers = activeModifiers,
        thresholdWarnings = warnings,
    }
end

function CorruptionService.getTraitAvailability(characterId: string): { traitId: string }
    local state = CorruptionService.getState(characterId)
    local band: CorruptionRules.CorruptionBand = state.band :: any
    local available = CorruptionRules.getTraitAvailabilityAtBand(band)
    return available :: any
end

function CorruptionService.clearState(characterId: string)
    states[characterId] = nil
    gainRateLimits[characterId] = nil
end

function CorruptionService.clearAll()
    table.clear(states)
    table.clear(gainRateLimits)
end

return CorruptionService
