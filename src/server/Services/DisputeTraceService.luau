--[[
    DisputeTraceService - correlation id trace recorder and dispute tooling.
    Records every stage of a combat exchange with clock metadata for latency reconciliation.
    Provides timeline export for debugging disputes and desyncs.
]]

local DisputeTraceService = {}

local MAX_FRAMES_PER_TRACE = 64

--[[
    A single trace frame for a combat exchange.
    Fields:
    - stage: string describing the processing stage
    - timestamp: server clock when frame was recorded
    - clientTimestamp: client clock at time of input (if available)
    - sequenceNumber: input sequence number
    - serverSeq: server-side sequence counter at time of frame
    - payload: stage-specific data
    - rejectionReason: present when a frame records a rejection
    - roundTripEstimate: estimated RTT in ms (if computed)
]]
export type DisputeFrame = {
    stage: string,
    timestamp: number,
    clientTimestamp: number?,
    sequenceNumber: number?,
    serverSeq: number?,
    payload: { [string]: any },
    rejectionReason: string?,
    roundTripEstimate: number?,
}

--[[
    A full trace for a single correlation id.
]]
export type DisputeTrace = {
    correlationId: string,
    createdAt: number,
    frames: { DisputeFrame },
    outcome: string?,
    rejected: boolean,
}

local traces: { [string]: DisputeTrace } = {}
local globalServerSeq = 0

local function nextServerSeq(): number
    globalServerSeq += 1
    return globalServerSeq
end

--[[
    Append a frame to a trace, creating the trace if it doesn't exist.
    Includes server clock and server seq for latency reconciliation.
    If clientTimestamp is provided, round-trip estimate is computed.
]]
function DisputeTraceService.append(
    correlationId: string,
    stage: string,
    payload: { [string]: any },
    opts: {
        clientTimestamp: number?,
        sequenceNumber: number?,
        rejectionReason: string?,
        roundTripEstimate: number?,
    }?
)
    if not traces[correlationId] then
        traces[correlationId] = {
            correlationId = correlationId,
            createdAt = os.clock(),
            frames = {},
            outcome = nil,
            rejected = false,
        }
    end

    local trace = traces[correlationId]
    if #trace.frames >= MAX_FRAMES_PER_TRACE then
        return
    end

    local frame: DisputeFrame = {
        stage = stage,
        timestamp = os.clock(),
        clientTimestamp = opts and opts.clientTimestamp or nil,
        sequenceNumber = opts and opts.sequenceNumber or nil,
        serverSeq = nextServerSeq(),
        payload = payload,
        rejectionReason = opts and opts.rejectionReason or nil,
        roundTripEstimate = opts and opts.roundTripEstimate or nil,
    }

    table.insert(trace.frames, frame)

    if opts and opts.rejectionReason then
        trace.rejected = true
    end
end

--[[
    Convenience overload that matches the old signature.
]]
function DisputeTraceService.appendLegacy(
    correlationId: string,
    stage: string,
    payload: { [string]: any }
)
    DisputeTraceService.append(correlationId, stage, payload)
end

--[[
    Record the final outcome for a trace.
]]
function DisputeTraceService.recordOutcome(
    correlationId: string,
    outcome: string,
    rejected: boolean?
)
    local trace = traces[correlationId]
    if not trace then
        return
    end
    trace.outcome = outcome
    if rejected == true then
        trace.rejected = true
    end
end

--[[
    Get a full trace by correlation id.
]]
function DisputeTraceService.getTrace(correlationId: string): DisputeTrace?
    return traces[correlationId]
end

--[[
    Get all traces that were rejected.
]]
function DisputeTraceService.getRejectedTraces(): { DisputeTrace }
    local result: { DisputeTrace } = {}
    for _, trace in pairs(traces) do
        if trace.rejected then
            table.insert(result, trace)
        end
    end
    return result
end

--[[
    Get all traces for a given source character id.
    Useful for player-centric dispute analysis.
]]
function DisputeTraceService.getTracesForSource(sourceId: string): { DisputeTrace }
    local result: { DisputeTrace } = {}
    for _, trace in pairs(traces) do
        for _, frame in ipairs(trace.frames) do
            if
                frame.payload
                and (frame.payload.sourceId == sourceId or frame.payload.playerId == sourceId)
            then
                table.insert(result, trace)
                break
            end
        end
    end
    return result
end

--[[
    Export a human-readable timeline for a trace.
    Returns nil if trace not found.
]]
function DisputeTraceService.exportTimeline(correlationId: string): {
    correlationId: string,
    frameCount: number,
    durationMs: number,
    rejected: boolean,
    outcome: string?,
    stages: { string },
    frames: {
        {
            stage: string,
            offsetMs: number,
            clientTs: number?,
            serverSeq: number?,
            rejection: string?,
            rttEstimate: number?,
        }
    },
}?
    local trace = traces[correlationId]
    if not trace or #trace.frames == 0 then
        return nil
    end

    local firstTimestamp = trace.frames[1].timestamp
    local stages: { string } = {}
    local frames: { any } = {}

    for _, frame in ipairs(trace.frames) do
        table.insert(stages, frame.stage)
        table.insert(frames, {
            stage = frame.stage,
            offsetMs = math.floor((frame.timestamp - firstTimestamp) * 1000),
            clientTs = frame.clientTimestamp,
            serverSeq = frame.serverSeq,
            rejection = frame.rejectionReason,
            rttEstimate = frame.roundTripEstimate,
        })
    end

    return {
        correlationId = correlationId,
        frameCount = #trace.frames,
        durationMs = math.floor((trace.frames[#trace.frames].timestamp - firstTimestamp) * 1000),
        rejected = trace.rejected,
        outcome = trace.outcome,
        stages = stages,
        frames = frames,
    }
end

--[[
    Export a diff between two traces (useful for dispute between two players).
    Returns nil if either trace not found.
]]
function DisputeTraceService.exportDiff(
    correlationIdA: string,
    correlationIdB: string
): {
    a: { [string]: any },
    b: { [string]: any },
    aFrameCount: number,
    bFrameCount: number,
    aOutcome: string?,
    bOutcome: string?,
}?
    local traceA = traces[correlationIdA]
    local traceB = traces[correlationIdB]
    if not traceA or not traceB then
        return nil
    end

    return {
        a = {
            correlationId = correlationIdA,
            frameCount = #traceA.frames,
            outcome = traceA.outcome,
            firstTimestamp = traceA.createdAt,
            lastTimestamp = traceA.frames[#traceA.frames].timestamp,
        },
        b = {
            correlationId = correlationIdB,
            frameCount = #traceB.frames,
            outcome = traceB.outcome,
            firstTimestamp = traceB.createdAt,
            lastTimestamp = traceB.frames[#traceB.frames].timestamp,
        },
        aFrameCount = #traceA.frames,
        bFrameCount = #traceB.frames,
        aOutcome = traceA.outcome,
        bOutcome = traceB.outcome,
    }
end

--[[
    Estimate round-trip time given client timestamp and server receipt time.
    This is a rough estimate useful for display.
]]
function DisputeTraceService.estimateRTT(clientTimestamp: number, serverTimestamp: number?): number
    local server = serverTimestamp or os.clock()
    local diffMs = (server - (clientTimestamp / 1000)) * 1000
    return math.max(0, math.floor(diffMs))
end

--[[
    Clear a specific trace.
]]
function DisputeTraceService.clear(correlationId: string)
    traces[correlationId] = nil
end

--[[
    Clear all traces (call between sessions).
]]
function DisputeTraceService.clearAll()
    table.clear(traces)
    globalServerSeq = 0
end

--[[
    Get trace count for monitoring.
]]
function DisputeTraceService.getTraceCount(): number
    local count = 0
    for _ in pairs(traces) do
        count += 1
    end
    return count
end

--[[
    Get all traces (for debugging).
]]
function DisputeTraceService.getAllTraces(): { DisputeTrace }
    local result: { DisputeTrace } = {}
    for _, trace in pairs(traces) do
        table.insert(result, trace)
    end
    return result
end

return DisputeTraceService
