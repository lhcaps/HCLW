--[[
    MatchmakingService - in-memory queue, ticket lifecycle, and instance allocation shell.
    Implements queue contracts for dungeon entry: enqueue → allocate → handoff → cleanup.
]]
-- selene: allow(incorrect_standard_library_use)

local GameConfig
local QueueSchema
local Utils
local TelemetryService

if script then
    GameConfig = require(script.Parent.Parent.Parent.Shared.Config.GameConfig)
    QueueSchema = require(script.Parent.Parent.Parent.Shared.Matchmaking.QueueSchema)
    Utils = require(script.Parent.Parent.Parent.Shared.Utils)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
else
    GameConfig = require('../../shared/Config/GameConfig')
    QueueSchema = require('../../shared/Matchmaking/QueueSchema')
    Utils = require('../../shared/Utils')
    TelemetryService = require('../Services/TelemetryService')
end

local MatchmakingService = {}

-- Queue state: keyed by queueId
local queues: { [string]: { [string]: any } } = {}
-- Ticket lock: prevent double-consume
local ticketLocks: { [string]: boolean } = {}
-- Orphan reservations: tickets that were allocated but handoff timed out
local orphanReservations: { [string]: any } = {}

local QUEUE_TIMEOUT_SECONDS = GameConfig.queueTicketTimeoutSeconds
local _ORPHAN_CLEANUP_INTERVAL = 60

function MatchmakingService.enqueue(
    queueId: string,
    playerId: string,
    region: string,
    partyId: string?,
    buildSnapshotHash: string?
): (any, string?)
    if not queues[queueId] then
        queues[queueId] = {}
    end

    -- Reject duplicate enqueue within TTL window
    for _, existing in pairs(queues[queueId]) do
        if existing.playerId == playerId and existing.expiresAt > os.time() then
            TelemetryService.emit('queue_duplicate_rejected', {
                playerId = playerId,
                queueId = queueId,
            })
            return nil, 'duplicate_ticket'
        end
    end

    local ticket = QueueSchema.createTicket(
        Utils.generateCorrelationId('queue'),
        queueId,
        playerId,
        region,
        os.time() + QUEUE_TIMEOUT_SECONDS,
        partyId
    );
    (ticket :: any).buildSnapshotHash = buildSnapshotHash or 'unknown'
    (ticket :: any).state = 'queued'
    (ticket :: any).enqueuedAt = os.clock()

    queues[queueId][ticket.ticketId] = ticket

    TelemetryService.emit('queue_enqueued', {
        ticketId = ticket.ticketId,
        queueId = queueId,
        playerId = playerId,
        region = region,
        partyId = partyId,
    })

    return ticket, nil
end

function MatchmakingService.dequeue(queueId: string, playerId: string): (any, string?)
    local queue = queues[queueId]
    if not queue then
        return nil, 'queue_not_found'
    end

    for ticketId, ticket in pairs(queue) do
        if ticket.playerId == playerId then
            if ticketLocks[ticketId] then
                return nil, 'ticket_locked'
            end
            queue[ticketId] = nil

            TelemetryService.emit('queue_dequeued', {
                ticketId = ticketId,
                queueId = queueId,
                playerId = playerId,
                waitSeconds = os.time() - ticket.enqueuedAt,
            })

            return ticket, nil
        end
    end

    return nil, 'ticket_not_found'
end

function MatchmakingService.getQueue(queueId: string): { [string]: any }
    return queues[queueId] or {}
end

function MatchmakingService.getQueueDepth(queueId: string): number
    local queue = queues[queueId]
    if not queue then
        return 0
    end
    local count = 0
    for _ in pairs(queue) do
        count += 1
    end
    return count
end

function MatchmakingService.getStaleTicketCount(queueId: string): number
    local queue = queues[queueId]
    if not queue then
        return 0
    end
    local now = os.time()
    local count = 0
    for _, ticket in pairs(queue) do
        if ticket.expiresAt <= now then
            count += 1
        end
    end
    return count
end

function MatchmakingService.allocate(queueId: string, size: number): ({ any }, string?)
    local queue = queues[queueId]
    if not queue or next(queue) == nil then
        return {}, 'queue_empty'
    end

    local now = os.time()
    local allocated: { any } = {}

    -- Sort by enqueuedAt (oldest first = FCFS)
    local sorted: { any } = {}
    for _, ticket in pairs(queue) do
        if ticket.expiresAt > now and not ticketLocks[ticket.ticketId] then
            table.insert(sorted, ticket)
        end
    end
    table.sort(sorted, function(a, b)
        if a.enqueuedAt ~= b.enqueuedAt then
            return a.enqueuedAt < b.enqueuedAt
        end
        -- Stable tiebreaker by ticketId
        return a.ticketId < b.ticketId
    end)

    for i = 1, math.min(size, #sorted) do
        local ticket = sorted[i]
        ticketLocks[ticket.ticketId] = true
        ticket.state = 'allocating'
        ticket.allocatedAt = now

        TelemetryService.emit('queue_allocated', {
            ticketId = ticket.ticketId,
            queueId = queueId,
            playerId = ticket.playerId,
            waitSeconds = now - ticket.enqueuedAt,
        })

        table.insert(allocated, ticket)
    end

    if #allocated == 0 then
        return {}, 'no_valid_tickets'
    end

    return allocated, nil
end

function MatchmakingService.confirmHandoff(ticketId: string): (boolean, string?)
    if not ticketLocks[ticketId] then
        return false, 'ticket_not_locked'
    end

    ticketLocks[ticketId] = nil

    -- Find and remove from queue
    for _queueId, queue in pairs(queues) do
        if queue[ticketId] then
            queue[ticketId] = nil
            break
        end
    end

    TelemetryService.emit('queue_handoff_confirmed', {
        ticketId = ticketId,
    })

    return true, nil
end

function MatchmakingService.abortHandoff(ticketId: string): (boolean, string?)
    if not ticketLocks[ticketId] then
        return false, 'ticket_not_locked'
    end

    -- Move to orphan pool for cleanup
    for _queueId, queue in pairs(queues) do
        if queue[ticketId] then
            orphanReservations[ticketId] = queue[ticketId];
            (orphanReservations[ticketId] :: any).orphanedAt = os.time()
            queue[ticketId] = nil
            break
        end
    end

    ticketLocks[ticketId] = nil

    TelemetryService.emit('queue_handoff_aborted', {
        ticketId = ticketId,
        reason = 'handoff_timeout',
    })

    return true, nil
end

function MatchmakingService.expireTickets(queueId: string): number
    local queue = queues[queueId]
    if not queue then
        return 0
    end

    local now = os.time()
    local expiredCount = 0

    for ticketId, ticket in pairs(queue) do
        if ticket.expiresAt <= now then
            queue[ticketId] = nil
            ticketLocks[ticketId] = nil
            expiredCount += 1

            TelemetryService.emit('queue_ticket_expired', {
                ticketId = ticketId,
                queueId = queueId,
                playerId = ticket.playerId,
            })
        end
    end

    return expiredCount
end

function MatchmakingService.cleanupOrphanReservations(): number
    local now = os.time()
    local cleaned = 0
    for ticketId, reservation in pairs(orphanReservations) do
        if reservation.orphanedAt and now - reservation.orphanedAt >= 30 then
            orphanReservations[ticketId] = nil
            cleaned += 1

            TelemetryService.emit('orphan_reservation_cleaned', {
                ticketId = ticketId,
                playerId = reservation.playerId,
                orphanedSeconds = now - reservation.orphanedAt,
            })
        end
    end
    return cleaned
end

function MatchmakingService.getOrphanCount(): number
    local count = 0
    for _ in pairs(orphanReservations) do
        count = count + 1
    end
    return count
end

function MatchmakingService.getQueueMetrics(queueId: string): {
    depth: number,
    staleCount: number,
    orphanCount: number,
}
    return {
        depth = MatchmakingService.getQueueDepth(queueId),
        staleCount = MatchmakingService.getStaleTicketCount(queueId),
        orphanCount = MatchmakingService.getOrphanCount(),
    }
end

function MatchmakingService._ageOrphan(ticketId: string, secondsAgo: number)
    if orphanReservations[ticketId] then
        (orphanReservations[ticketId] :: any).orphanedAt = os.time() - secondsAgo
    end
end

function MatchmakingService.clearQueue(queueId: string)
    queues[queueId] = nil
end

function MatchmakingService.clearAll()
    for k in pairs(queues) do
        queues[k] = nil
    end
    table.clear(ticketLocks)
    table.clear(orphanReservations)
end

return MatchmakingService
