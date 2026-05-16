--[[
    PermadeathService - alive -> downed -> death_pending -> dead -> archived.
]]
-- selene: allow(incorrect_standard_library_use)

local DeathSchema
local Utils
local TelemetryService
local InMemoryProfileAdapter
local CorruptionService

if script then
    DeathSchema = require(script.Parent.Parent.Parent.Shared.Persistence.DeathSchema)
    Utils = require(script.Parent.Parent.Parent.Shared.Utils)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
    InMemoryProfileAdapter = require(script.Parent.InMemoryProfileAdapter)
    CorruptionService = require(script.Parent.Parent.Progression.CorruptionService)
else
    DeathSchema = require('../../shared/Persistence/DeathSchema')
    Utils = require('../../shared/Utils')
    TelemetryService = require('../Services/TelemetryService')
    InMemoryProfileAdapter = require('./InMemoryProfileAdapter')
    CorruptionService = require('../Progression/CorruptionService')
end

local PermadeathService = {}

local states: { [string]: string } = {}
local recordsByCharacter: { [string]: any } = {}

function PermadeathService.beginDowned(characterId: string, cause: string): any
    local record =
        DeathSchema.createRecord(Utils.generateCorrelationId('death'), characterId, cause)
    states[characterId] = 'downed'
    recordsByCharacter[characterId] = record
    TelemetryService.emit('death_downed', {
        characterId = characterId,
        deathRecordId = record.deathRecordId,
    })
    return record
end

function PermadeathService.markDeathPending(characterId: string): (boolean, string?)
    local record = recordsByCharacter[characterId]
    if not record then
        return false, 'no_death_record'
    end

    record.state = 'death_pending'
    states[characterId] = 'death_pending'
    InMemoryProfileAdapter.writeDeathRecord(record.deathRecordId, record)
    TelemetryService.emit('death_pending', {
        characterId = characterId,
        deathRecordId = record.deathRecordId,
    })
    return true, nil
end

function PermadeathService.resolveDeath(characterId: string): (boolean, string?)
    local record = recordsByCharacter[characterId]
    if not record then
        return false, 'no_death_record'
    end

    local corruptionContext = nil
    if CorruptionService then
        corruptionContext = CorruptionService.getDeathSeverityContext(characterId)
    end

    record.state = 'dead'
    record.resolvedAt = os.time()
    states[characterId] = 'dead'

    if corruptionContext then
        (record :: any).metadata = (record :: any).metadata or {}
        (record :: any).metadata.corruptionBand = corruptionContext.band;
        (record :: any).metadata.corruptionValue = corruptionContext.value;
        (record :: any).metadata.severityTier =
            PermadeathService.computeSeverityTier(corruptionContext);
        (record :: any).metadata.sources = corruptionContext.sources
    end

    InMemoryProfileAdapter.writeDeathRecord(record.deathRecordId, record)
    TelemetryService.emit('death_resolved', {
        characterId = characterId,
        deathRecordId = record.deathRecordId,
        corruptionBand = if corruptionContext then corruptionContext.band else nil,
        severityTier = if corruptionContext
            then PermadeathService.computeSeverityTier(corruptionContext)
            else 1,
    })
    return true, nil
end

function PermadeathService.computeSeverityTier(
    corruptionContext: { band: string?, value: number? }?
): number
    if not corruptionContext or not corruptionContext.band then
        return 1
    end
    local band = corruptionContext.band
    if band == 'terminal' or band == 'nightmare' then
        return 4
    elseif band == 'volatile' or band == 'fractured' then
        return 3
    elseif band == 'pressured' or band == 'tainted' then
        return 2
    end
    return 1
end

function PermadeathService.archiveDeath(characterId: string): (boolean, string?)
    local record = recordsByCharacter[characterId]
    if not record then
        return false, 'no_death_record'
    end

    record.state = 'archived'
    record.archivedAt = os.time()
    states[characterId] = 'archived'
    InMemoryProfileAdapter.writeDeathRecord(record.deathRecordId, record)
    TelemetryService.emit('death_archived', {
        characterId = characterId,
        deathRecordId = record.deathRecordId,
    })
    return true, nil
end

function PermadeathService.getState(characterId: string): string
    return states[characterId] or 'alive'
end

function PermadeathService.getRecord(characterId: string)
    return recordsByCharacter[characterId]
end

return PermadeathService
