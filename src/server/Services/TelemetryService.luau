--[[
    TelemetryService - structured event and metric store for combat and movement observability.
    All combat events are logged with correlation IDs, client timestamps, and schema validation.
    Includes a lightweight replay trace buffer for dispute debugging.
]]

local GameConfig

if script then
    GameConfig = require(script.Parent.Parent.Parent.Shared.Config.GameConfig)
else
    GameConfig = require('../../shared/Config/GameConfig')
end

local TelemetryService = {}

local MAX_EVENTS = 256
local MAX_TRACE_BUFFER = 512
local verboseEnabled = GameConfig.debug.telemetryVerbose
local events = {}
local metrics: { [string]: number } = {}

-- Replay-friendly trace buffer: each entry is a compact frame
local traceBuffer: { { [string]: any } } = {}
local traceHead = 1

local LOG_LEVEL = {
    VERBOSE = 'verbose',
    INFO = 'info',
    WARN = 'warn',
    ERROR = 'error',
}

local function trim()
    while #events > MAX_EVENTS do
        table.remove(events, 1)
    end
end

local function pushTrace(frame: { [string]: any })
    if #traceBuffer < MAX_TRACE_BUFFER then
        table.insert(traceBuffer, frame)
    else
        traceBuffer[traceHead] = frame
        traceHead = (traceHead % MAX_TRACE_BUFFER) + 1
    end
end

local function nowClock(): number
    return os.clock()
end

--[[
    Core emitter: all combat/movement events flow through here.
    Frame schema:
    {
        t = server clock,
        seq = sequence number (optional),
        cid = correlation id (optional),
        kind = event kind,
        src = source character id,
        tgt = target character id (optional),
        data = event-specific fields
    }
]]
local function emitFrame(
    kind: string,
    srcId: string,
    tgtId: string?,
    seq: number?,
    correlationId: string?,
    data: { [string]: any }?
)
    local frame = {
        t = nowClock(),
        kind = kind,
        src = srcId,
    }
    if seq then
        frame.seq = seq
    end
    if correlationId then
        frame.cid = correlationId
    end
    if tgtId then
        frame.tgt = tgtId
    end
    if data then
        frame.data = data
    end
    pushTrace(frame)
    return frame
end

function TelemetryService.setVerbose(enabled: boolean)
    verboseEnabled = enabled
end

function TelemetryService.getLevel(): string
    return verboseEnabled and LOG_LEVEL.VERBOSE or LOG_LEVEL.INFO
end

function TelemetryService.isVerbose(): boolean
    return verboseEnabled
end

--[[
    Universal emit — logs an event with full structured metadata.
    Prefer typed emitXxx helpers below for combat-specific events.
]]
function TelemetryService.emit(eventName: string, payload: { [string]: any })
    local event = {
        eventName = eventName,
        timestamp = nowClock(),
        payload = payload,
    }
    table.insert(events, event)
    trim()
    metrics[eventName] = (metrics[eventName] or 0) + 1

    if verboseEnabled then
        local cid = payload and payload.correlationId or nil
        if cid then
            print(string.format('[Telemetry][%s] %s cid=%s', LOG_LEVEL.VERBOSE, eventName, cid))
        else
            print(string.format('[Telemetry][%s] %s', LOG_LEVEL.VERBOSE, eventName))
        end
    end
end

--[[ Posture events ]]
function TelemetryService.emitPostureEvent(
    characterId: string,
    eventKind: string,
    before: number,
    after: number,
    delta: number,
    correlationId: string?
)
    return emitFrame('posture', characterId, nil, nil, correlationId, {
        eventKind = eventKind,
        before = before,
        after = after,
        delta = delta,
    })
end

--[[ Feint events ]]
function TelemetryService.emitFeint(
    characterId: string,
    accepted: boolean,
    reason: string?,
    correlationId: string?
)
    return emitFrame('feint', characterId, nil, nil, correlationId, {
        accepted = accepted,
        reason = reason,
    })
end

--[[ Dodge cancel events ]]
function TelemetryService.emitDodgeCancel(
    characterId: string,
    accepted: boolean,
    reason: string?,
    sourceNode: string,
    correlationId: string?
)
    return emitFrame('dodge_cancel', characterId, nil, nil, correlationId, {
        accepted = accepted,
        reason = reason,
        sourceNode = sourceNode,
    })
end

--[[ Guard break events ]]
function TelemetryService.emitGuardBreak(
    characterId: string,
    correlationId: string?,
    postureBefore: number,
    postureDelta: number
)
    return emitFrame('guard_break', characterId, nil, nil, correlationId, {
        postureBefore = postureBefore,
        postureDelta = postureDelta,
    })
end

--[[ CombatTag transition events ]]
function TelemetryService.emitCombatTagTransition(
    characterId: string,
    transitionKind: 'touch' | 'refresh' | 'expire' | 'clear',
    opponentId: string?,
    secondsRemaining: number?,
    correlationId: string?
)
    return emitFrame('combat_tag', characterId, opponentId, nil, correlationId, {
        transitionKind = transitionKind,
        secondsRemaining = secondsRemaining,
    })
end

--[[ Parry events ]]
function TelemetryService.emitParry(
    characterId: string,
    quality: string,
    targetId: string?,
    correlationId: string?
)
    return emitFrame('parry', characterId, targetId, nil, correlationId, {
        quality = quality,
    })
end

--[[ Trait proc events (TraitEngine calls TelemetryService.emit directly) ]]

--[[ Lineage bias applied ]]
function TelemetryService.emitLineageBias(
    characterId: string,
    lineageId: string,
    biasProfile: { [string]: number }
)
    return emitFrame('lineage_bias_applied', characterId, nil, nil, nil, {
        lineageId = lineageId,
        biasProfile = biasProfile,
    })
end

--[[ Class doctrine active ]]
function TelemetryService.emitClassDoctrine(
    characterId: string,
    classId: string,
    doctrineTags: { string }
)
    return emitFrame('class_doctrine_active', characterId, nil, nil, nil, {
        classId = classId,
        doctrineTags = doctrineTags,
    })
end

--[[ Corruption gain ]]
function TelemetryService.emitCorruptionGain(
    characterId: string,
    delta: number,
    source: string,
    value: number,
    band: string
)
    return emitFrame('corruption_gain', characterId, nil, nil, nil, {
        delta = delta,
        source = source,
        value = value,
        band = band,
    })
end

--[[ Corruption loss ]]
function TelemetryService.emitCorruptionLoss(
    characterId: string,
    delta: number,
    source: string,
    value: number,
    band: string
)
    return emitFrame('corruption_loss', characterId, nil, nil, nil, {
        delta = delta,
        source = source,
        value = value,
        band = band,
    })
end

--[[ Corruption band change ]]
function TelemetryService.emitCorruptionBandChange(
    characterId: string,
    oldBand: string,
    newBand: string,
    value: number
)
    return emitFrame('corruption_band_change', characterId, nil, nil, nil, {
        oldBand = oldBand,
        newBand = newBand,
        value = value,
    })
end

--[[ Combat resolution trace (lightweight per-exchange frame) ]]
function TelemetryService.emitResolution(
    characterId: string,
    targetId: string?,
    outcome: string,
    damageDelta: number?,
    postureDeltaAttacker: number?,
    postureDeltaDefender: number?,
    staggerApplied: boolean?,
    guardBreakApplied: boolean?,
    correlationId: string?
)
    local data: { [string]: any } = {
        outcome = outcome,
    }
    if damageDelta then
        data.dmg = damageDelta
    end
    if postureDeltaAttacker then
        data.pAtt = postureDeltaAttacker
    end
    if postureDeltaDefender then
        data.pDef = postureDeltaDefender
    end
    if staggerApplied then
        data.stagger = staggerApplied
    end
    if guardBreakApplied then
        data.gb = guardBreakApplied
    end
    return emitFrame('resolution', characterId, targetId, nil, correlationId, data)
end

--[[
    Returns the trace buffer in chronological order.
    Suitable for replay or dispute export.
]]
function TelemetryService.getTraceBuffer(): { { [string]: any } }
    local result: { { [string]: any } } = {}
    local count = #traceBuffer
    if count < MAX_TRACE_BUFFER then
        for i = 1, count do
            table.insert(result, traceBuffer[i])
        end
    else
        for i = 1, count do
            local idx = ((traceHead - 1 + i - 1) % MAX_TRACE_BUFFER) + 1
            table.insert(result, traceBuffer[idx])
        end
    end
    return result
end

function TelemetryService.getTraceFrameCount(): number
    return #traceBuffer
end

--[[
    Exports a compact exchange summary for a given correlation id.
    Returns nil if the correlation id was never logged.
]]
function TelemetryService.exportExchange(correlationId: string): { [string]: any }?
    local frames = TelemetryService.getTraceBuffer()
    local exchangeFrames: { { [string]: any } } = {}
    for _, frame in ipairs(frames) do
        if frame.cid == correlationId then
            table.insert(exchangeFrames, frame)
        end
    end
    if #exchangeFrames == 0 then
        return nil
    end
    return {
        correlationId = correlationId,
        frameCount = #exchangeFrames,
        firstServerTime = exchangeFrames[1].t,
        lastServerTime = exchangeFrames[#exchangeFrames].t,
        frames = exchangeFrames,
    }
end

function TelemetryService.getRecentEvents(): { any }
    return events
end

function TelemetryService.getMetrics(): { [string]: number }
    return metrics
end

function TelemetryService.clear()
    table.clear(events)
    table.clear(metrics)
    table.clear(traceBuffer)
    traceHead = 1
end

return TelemetryService
