--[[
    AntiAbuseService - shared rate limit, anomaly tracking, and remote validation layer.
    All validation flows through this module; no combat remote bypasses it.
]]

local AntiAbuseService = {}

--[[
    Rate limit rules keyed by channel.
    windowMs: time window in milliseconds
    maxCount: max requests allowed in that window
    severity: 'low' | 'medium' | 'high' — drives anomaly scoring
]]
export type RateLimitRule = {
    windowMs: number,
    maxCount: number,
    severity: 'low' | 'medium' | 'high',
}

local rules: { [string]: RateLimitRule } = {
    combat = {
        windowMs = 1000,
        maxCount = 10,
        severity = 'high',
    },
    movement = {
        windowMs = 1000,
        maxCount = 20,
        severity = 'medium',
    },
    parry = {
        windowMs = 500,
        maxCount = 4,
        severity = 'medium',
    },
    dodge = {
        windowMs = 500,
        maxCount = 3,
        severity = 'high',
    },
    feint = {
        windowMs = 1000,
        maxCount = 6,
        severity = 'low',
    },
    block = {
        windowMs = 500,
        maxCount = 8,
        severity = 'low',
    },
}

--[[
    Per-actor rate limit buckets.
    firstAt: start of current window
    count: requests in current window
    anomalies: consecutive rejections from this channel
    totalAnomalies: all-time anomaly count for reporting
]]
export type RateLimitBucket = {
    firstAt: number,
    count: number,
    anomalies: number,
    totalAnomalies: number,
}

local buckets: { [string]: RateLimitBucket } = {}
local actorAnomalyScores: { [string]: number } = {}
local sequenceRegistry: { [string]: number } = {}

-- Dev toggle
local globalEnabled = true

local ANOMALY_WEIGHTS: { [string]: number } = {
    rate_limited = 10,
    invalid_payload = 15,
    missing_required_key = 20,
    invalid_context = 25,
    permission_denied = 30,
    cooldown = 5,
}

function AntiAbuseService.configure(channel: string, windowMs: number, maxCount: number)
    rules[channel] = {
        windowMs = windowMs,
        maxCount = maxCount,
        severity = 'medium',
    }
end

function AntiAbuseService.setEnabled(enabled: boolean)
    globalEnabled = enabled
end

function AntiAbuseService.isEnabled(): boolean
    return globalEnabled
end

--[[
    Core rate limit check.
    Returns (allowed, reason, isAnomaly)
]]
function AntiAbuseService.check(
    channel: string,
    actorId: string,
    nowMs: number
): (boolean, string?, boolean)
    if not globalEnabled then
        return true, nil, false
    end

    local rule = rules[channel]
    if not rule then
        return true, nil, false
    end

    local bucketId = channel .. ':' .. actorId
    local bucket = buckets[bucketId]

    if not bucket or nowMs - bucket.firstAt > rule.windowMs then
        buckets[bucketId] = {
            firstAt = nowMs,
            count = 1,
            anomalies = 0,
            totalAnomalies = bucket and bucket.totalAnomalies or 0,
        }
        return true, nil, false
    end

    bucket.count += 1
    if bucket.count > rule.maxCount then
        bucket.anomalies += 1
        bucket.totalAnomalies += 1

        local scoreKey = actorId
        actorAnomalyScores[scoreKey] = (actorAnomalyScores[scoreKey] or 0)
            + ANOMALY_WEIGHTS.rate_limited

        return false, 'rate_limited', true
    end

    return true, nil, false
end

--[[
    Record a validation rejection (not rate limit, but semantic rejection).
    Accumulates anomaly score for the actor.
]]
function AntiAbuseService.recordRejection(
    actorId: string,
    channel: string,
    reason: string,
    severity: 'low' | 'medium' | 'high'?
)
    if not globalEnabled then
        return
    end

    local severityMult: number = if severity == 'high'
        then 2
        elseif severity == 'medium' then 1.5
        else 1
    local weight = (ANOMALY_WEIGHTS[reason] or 10) * severityMult
    actorAnomalyScores[actorId] = (actorAnomalyScores[actorId] or 0) + weight

    local bucketId = channel .. ':' .. actorId
    local bucket = buckets[bucketId]
    if bucket then
        bucket.anomalies += 1
        bucket.totalAnomalies += 1
    end
end

--[[
    Basic payload shape validation — checks required keys exist.
]]
function AntiAbuseService.validateShape(payload: any, requiredKeys: { string }): (boolean, string?)
    if type(payload) ~= 'table' then
        return false, 'invalid_payload'
    end
    for _, key in ipairs(requiredKeys) do
        if payload[key] == nil then
            return false, string.format('missing_required_key:%s', key)
        end
    end
    return true, nil
end

--[[
    Validate combat input type against allowed set.
]]
function AntiAbuseService.validateInputType(inputType: string?): (boolean, string?)
    if not inputType then
        return false, 'missing_required_key:inputType'
    end

    local VALID_INPUTS: { [string]: boolean } = {
        attack = true,
        heavy_attack = true,
        air_attack = true,
        downslam = true,
        interact = true,
        carry_body = true,
        grip_body = true,
        vent = true,
        parry = true,
        dodge = true,
        dodge_cancel = true,
        feint = true,
        block = true,
        block_on = true,
        block_off = true,
    }

    if not VALID_INPUTS[inputType] then
        return false, string.format('invalid_input_type:%s', tostring(inputType))
    end

    return true, nil
end

--[[
    Validate sequence number is strictly increasing.
    Prevents replay attacks.
]]
function AntiAbuseService.validateSequence(
    actorId: string,
    sequenceNumber: number,
    _nowMs: number
): (boolean, string?)
    local lastSeq = sequenceRegistry[actorId]
    if lastSeq and sequenceNumber <= lastSeq then
        return false, string.format('sequence_not_advancing:%d_vs_last:%d', sequenceNumber, lastSeq)
    end

    sequenceRegistry[actorId] = sequenceNumber
    return true, nil
end

--[[
    Get anomaly score for an actor.
]]
function AntiAbuseService.getAnomalyScore(actorId: string): number
    return actorAnomalyScores[actorId] or 0
end

--[[
    Get anomaly bucket for a channel+actor.
]]
function AntiAbuseService.getAnomalyCount(channel: string, actorId: string): number
    local bucket = buckets[channel .. ':' .. actorId]
    if not bucket then
        return 0
    end
    return bucket.anomalies
end

--[[
    Get total anomalies for a channel+actor.
]]
function AntiAbuseService.getTotalAnomalies(channel: string, actorId: string): number
    local bucket = buckets[channel .. ':' .. actorId]
    if not bucket then
        return 0
    end
    return bucket.totalAnomalies
end

--[[
    Returns whether an actor is flagged as suspicious based on their score.
    score > 100 = exploit confirmed (server action recommended)
    score > 50 = suspicious (increase monitoring)
]]
function AntiAbuseService.isFlagged(actorId: string): boolean
    return (actorAnomalyScores[actorId] or 0) > 50
end

--[[
    Decay anomaly scores over time to prevent permanent flags.
    Call this periodically (e.g., every 10s).
]]
function AntiAbuseService.decayScores(decayPercent: number?)
    local decay = (decayPercent or 0.1) / 100
    for actorId, score in pairs(actorAnomalyScores) do
        local newScore = score * (1 - decay)
        if newScore < 1 then
            actorAnomalyScores[actorId] = nil
        else
            actorAnomalyScores[actorId] = newScore
        end
    end

    for _, bucket in pairs(buckets) do
        bucket.anomalies = 0
    end
end

--[[
    Reset all state (for testing).
]]
function AntiAbuseService.clearAll()
    table.clear(buckets)
    table.clear(actorAnomalyScores)
    table.clear(sequenceRegistry)
end

--[[
    Get debug summary for an actor.
]]
function AntiAbuseService.getDebugSummary(actorId: string): { [string]: any }
    local summary: { [string]: any } = {
        anomalyScore = actorAnomalyScores[actorId] or 0,
        isFlagged = AntiAbuseService.isFlagged(actorId),
        channels = {},
    }

    for channel: string, rule: RateLimitRule in pairs(rules) do
        local bucketId = channel .. ':' .. actorId
        local bucket = buckets[bucketId]
        summary.channels[channel] = {
            count = bucket and bucket.count or 0,
            anomalies = bucket and bucket.anomalies or 0,
            totalAnomalies = bucket and bucket.totalAnomalies or 0,
            rule = {
                windowMs = rule.windowMs,
                maxCount = rule.maxCount,
            },
        }
    end

    return summary
end

return AntiAbuseService
