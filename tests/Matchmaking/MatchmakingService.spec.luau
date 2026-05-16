--[[
    MatchmakingService regression suite — PR-029
    Coverage: dedup, allocate → confirmHandoff → abortHandoff, ticket lock,
    orphan reservations, TTL cleanup, metrics panel, AllocationPayload, anti-hop.
]]

local MatchmakingService = require('../../src/server/Matchmaking/MatchmakingService')
local QueueSchema = require('../../src/shared/Matchmaking/QueueSchema')
local Utils = require('../../src/shared/Utils')

local passed = 0
local failed = 0

local function assertEqual(actual, expected, label)
    if actual ~= expected then
        error(string.format('%s: expected %s, got %s', label, tostring(expected), tostring(actual)))
    end
end

local function assertTrue(value, label)
    if not value then
        error(label)
    end
end

local function assertNil(value, label)
    if value ~= nil then
        error(string.format('%s: expected nil, got %s', label, tostring(value)))
    end
end

local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed += 1
        print(string.format('[PASS] MatchmakingService.%s', name))
    else
        failed += 1
        print(string.format('[FAIL] MatchmakingService.%s\n  %s', name, err))
    end
end

--============================================
--  Setup / Teardown
--============================================

local function setup()
    MatchmakingService.clearAll()
end

--============================================
--  A. Dedup — duplicate ticket rejection
--============================================

test('enqueue rejects duplicate within TTL window', function()
    setup()
    local ticket1, err1 = MatchmakingService.enqueue('q1', 'player_dup', 'ap-southeast')
    assertTrue(ticket1 ~= nil, 'first enqueue succeeds')
    assertNil(err1, 'no error on first enqueue')

    local ticket2, err2 = MatchmakingService.enqueue('q1', 'player_dup', 'ap-southeast')
    assertNil(ticket2, 'duplicate ticket is nil')
    assertEqual(err2, 'duplicate_ticket', 'duplicate rejection reason')
end)

test('same player can re-enqueue after TTL expires', function()
    setup()
    local ticket1, _ = MatchmakingService.enqueue('q_ttl', 'player_ttl', 'ap-southeast')
    assertTrue(ticket1 ~= nil, 'first enqueue succeeds')

    -- Simulate TTL expiry by directly manipulating expiresAt
    ticket1.expiresAt = os.time() - 1
    local ticket2, err2 = MatchmakingService.enqueue('q_ttl', 'player_ttl', 'ap-southeast')
    assertTrue(ticket2 ~= nil, 're-enqueue after expiry succeeds')
    assertNil(err2, 'no error after expiry')
end)

test('different players in same queue do not conflict', function()
    setup()
    local t1, _ = MatchmakingService.enqueue('q_shared', 'player_a', 'ap-southeast')
    local t2, _ = MatchmakingService.enqueue('q_shared', 'player_b', 'ap-southeast')
    assertTrue(t1 ~= nil and t2 ~= nil, 'different players both enqueued')
end)

--============================================
--  B. Lifecycle — allocate → confirmHandoff → abortHandoff
--============================================

test('allocate consumes tickets in FCFS order', function()
    setup()
    MatchmakingService.enqueue('q_fcfs', 'player_oldest', 'ap-southeast')
    -- slight delay would occur in real scenario; order preserved by enqueuedAt
    MatchmakingService.enqueue('q_fcfs', 'player_newer', 'ap-southeast')

    local allocated, err = MatchmakingService.allocate('q_fcfs', 2)
    assertTrue(err == nil, 'allocate succeeds')
    assertEqual(#allocated, 2, 'two tickets allocated')
    -- Oldest first
    assertEqual(allocated[1].playerId, 'player_oldest', 'oldest ticket first')
    assertEqual(allocated[2].playerId, 'player_newer', 'newer ticket second')
end)

test('allocate returns empty when queue is empty', function()
    setup()
    local allocated, err = MatchmakingService.allocate('q_empty', 1)
    assertEqual(#allocated, 0, 'no tickets allocated from empty queue')
    assertEqual(err, 'queue_empty', 'error is queue_empty')
end)

test('allocate skips expired tickets', function()
    setup()
    local t1, _ = MatchmakingService.enqueue('q_expired', 'player_good', 'ap-southeast')
    t1.expiresAt = os.time() - 10
    MatchmakingService.enqueue('q_expired', 'player_late', 'ap-southeast')

    local allocated, err = MatchmakingService.allocate('q_expired', 2)
    assertEqual(#allocated, 1, 'only unexpired ticket allocated')
    assertEqual(allocated[1].playerId, 'player_late', 'expired ticket skipped')
end)

test('confirmHandoff removes ticket and clears lock', function()
    setup()
    MatchmakingService.enqueue('q_confirm', 'player_confirm', 'ap-southeast')
    local allocated, _ = MatchmakingService.allocate('q_confirm', 1)
    local ticketId = allocated[1].ticketId

    local ok, err = MatchmakingService.confirmHandoff(ticketId)
    assertTrue(ok, 'confirmHandoff succeeds')
    assertNil(err, 'no error on confirm')

    -- Second confirm should fail — lock already cleared
    local ok2, err2 = MatchmakingService.confirmHandoff(ticketId)
    assertTrue(ok2 == false or ok2 == nil, 'double confirm fails')
    assertEqual(err2, 'ticket_not_locked', 'error is ticket_not_locked')
end)

test('abortHandoff moves ticket to orphan pool and clears lock', function()
    setup()
    MatchmakingService.enqueue('q_abort', 'player_abort', 'ap-southeast')
    local allocated, _ = MatchmakingService.allocate('q_abort', 1)
    local ticketId = allocated[1].ticketId

    local ok, err = MatchmakingService.abortHandoff(ticketId)
    assertTrue(ok, 'abortHandoff succeeds')
    assertNil(err, 'no error on abort')

    -- Orphan is now in orphanReservations
    local orphanCount = MatchmakingService.getOrphanCount()
    assertTrue(orphanCount > 0, 'orphan reservation created')

    -- Double abort should fail
    local ok2, err2 = MatchmakingService.abortHandoff(ticketId)
    assertTrue(ok2 == false or ok2 == nil, 'double abort fails')
    assertEqual(err2, 'ticket_not_locked', 'error is ticket_not_locked')
end)

test('abortHandoff ticket can be cleaned up after TTL', function()
    setup()
    MatchmakingService.enqueue('q_orphan_clean', 'player_orphan_clean', 'ap-southeast')
    local allocated, _ = MatchmakingService.allocate('q_orphan_clean', 1)
    local ticketId = allocated[1].ticketId
    MatchmakingService.abortHandoff(ticketId)

    -- Orphan created
    assertTrue(MatchmakingService.getOrphanCount() > 0, 'orphan reservation created')

    -- Age it past TTL so cleanup fires
    MatchmakingService._ageOrphan(ticketId, 31)
    local cleaned = MatchmakingService.cleanupOrphanReservations()
    assertEqual(cleaned, 1, 'orphan reservation cleaned after TTL')
end)

--============================================
--  C. Ticket lock — prevents double-consume
--============================================

test('allocate locks tickets to prevent double-consume', function()
    setup()
    MatchmakingService.enqueue('q_lock', 'player_locked', 'ap-southeast')
    local allocated, _ = MatchmakingService.allocate('q_lock', 1)
    local ticketId = allocated[1].ticketId
    assertEqual(allocated[1].state, 'allocating', 'ticket state is allocating')

    -- Second allocate should skip the locked ticket
    local allocated2, _ = MatchmakingService.allocate('q_lock', 1)
    assertEqual(#allocated2, 0, 'locked ticket not re-allocated')
end)

test('expireTickets removes stale tickets and clears locks', function()
    setup()
    local t1, _ = MatchmakingService.enqueue('q_exp', 'player_stale', 'ap-southeast')
    t1.expiresAt = os.time() - 5
    MatchmakingService.enqueue('q_exp', 'player_fresh', 'ap-southeast')

    local expiredCount = MatchmakingService.expireTickets('q_exp')
    assertEqual(expiredCount, 1, 'one ticket expired')

    local depth = MatchmakingService.getQueueDepth('q_exp')
    assertEqual(depth, 1, 'queue now has one ticket remaining')
end)

test('dequeue removes player from queue', function()
    setup()
    MatchmakingService.enqueue('q_deq', 'player_deq', 'ap-southeast')
    local removed, err = MatchmakingService.dequeue('q_deq', 'player_deq')
    assertTrue(removed ~= nil, 'dequeue returns ticket')
    assertEqual(removed.playerId, 'player_deq', 'dequeued correct player')
    assertNil(err, 'no error on dequeue')

    local depth = MatchmakingService.getQueueDepth('q_deq')
    assertEqual(depth, 0, 'queue is empty after dequeue')
end)

test('dequeue fails for unknown player', function()
    setup()
    local removed, err = MatchmakingService.dequeue('q_noexist', 'ghost_player')
    assertNil(removed, 'nil ticket for unknown player')
    assertEqual(err, 'queue_not_found', 'error for missing queue')
end)

--============================================
--  D. Metrics panel
--============================================

test('getQueueDepth returns correct count', function()
    setup()
    assertEqual(MatchmakingService.getQueueDepth('q_depth'), 0, 'empty queue depth is 0')
    MatchmakingService.enqueue('q_depth', 'p1', 'ap-southeast')
    assertEqual(MatchmakingService.getQueueDepth('q_depth'), 1, 'depth is 1')
    MatchmakingService.enqueue('q_depth', 'p2', 'ap-southeast')
    assertEqual(MatchmakingService.getQueueDepth('q_depth'), 2, 'depth is 2')
end)

test('getStaleTicketCount counts only expired', function()
    setup()
    local t1, _ = MatchmakingService.enqueue('q_stale', 'p_stale', 'ap-southeast')
    t1.expiresAt = os.time() - 100
    MatchmakingService.enqueue('q_stale', 'p_good', 'ap-southeast')

    local stale = MatchmakingService.getStaleTicketCount('q_stale')
    assertEqual(stale, 1, 'one stale ticket counted')
end)

test('getQueueMetrics returns all three metrics', function()
    setup()
    local t1, _ = MatchmakingService.enqueue('q_metrics', 'p_metrics', 'ap-southeast')
    t1.expiresAt = os.time() - 50

    local metrics = MatchmakingService.getQueueMetrics('q_metrics')
    assertTrue(metrics.depth ~= nil, 'metrics has depth')
    assertTrue(metrics.staleCount ~= nil, 'metrics has staleCount')
    assertTrue(metrics.orphanCount ~= nil, 'metrics has orphanCount')
end)

--============================================
--  E. Allocation payload schema
--============================================

test('newAllocationPayload creates valid payload with all fields', function()
    local payload = QueueSchema.newAllocationPayload('silent_bell_trial', 12345, {
        { playerId = 'p1', characterId = 'c1', ticketId = 't1' },
        { playerId = 'p2', characterId = 'c2', ticketId = 't2' },
    }, {
        p1 = {
            classId = 'vanguard',
            lineageId = 'human',
            traitIds = { 'iron_breath' },
            weaponId = 'sword_basic',
        },
        p2 = {
            classId = 'duelist',
            lineageId = 'beastborn',
            traitIds = { 'grave_step' },
            weaponId = nil,
        },
    }, { p1 = 0, p2 = 15 }, 'v1-w7-alpha')

    assertEqual(payload.sliceId, 'silent_bell_trial', 'sliceId correct')
    assertEqual(payload.runSeed, 12345, 'runSeed correct')
    assertEqual(#payload.playerList, 2, 'playerList has 2 entries')
    assertTrue(payload.classLineageTraitSnapshot['p1'] ~= nil, 'snapshot has player1')
    assertTrue(payload.classLineageTraitSnapshot['p2'] ~= nil, 'snapshot has player2')
    assertEqual(payload.corruptionBaseline['p1'], 0, 'corruption baseline p1')
    assertEqual(payload.corruptionBaseline['p2'], 15, 'corruption baseline p2')
    assertEqual(payload.versionHash, 'v1-w7-alpha', 'versionHash correct')
    assertTrue(payload.timestamp > 0, 'timestamp is set')
end)

test('enqueue accepts buildSnapshotHash parameter', function()
    setup()
    local ticket, err = MatchmakingService.enqueue(
        'q_build',
        'player_build',
        'ap-southeast',
        nil,
        'snapshot_hash_v1'
    )
    assertTrue(ticket ~= nil, 'enqueue with snapshot hash succeeds')
    assertEqual((ticket :: any).buildSnapshotHash, 'snapshot_hash_v1', 'snapshot hash stored')
    assertNil(err, 'no error')
end)

--============================================
--  F. Idempotency — no double-apply
--============================================

test('confirmHandoff twice fails second time', function()
    setup()
    MatchmakingService.enqueue('q_idem', 'player_idem', 'ap-southeast')
    local allocated, _ = MatchmakingService.allocate('q_idem', 1)
    local ticketId = allocated[1].ticketId

    local ok1, _ = MatchmakingService.confirmHandoff(ticketId)
    assertTrue(ok1, 'first confirm succeeds')

    local ok2, err2 = MatchmakingService.confirmHandoff(ticketId)
    assertTrue(ok2 == false or ok2 == nil, 'second confirm fails')
    assertEqual(err2, 'ticket_not_locked', 'error confirms idempotency violation')
end)

test('abortHandoff twice fails second time', function()
    setup()
    MatchmakingService.enqueue('q_idem_abort', 'player_idem_abort', 'ap-southeast')
    local allocated, _ = MatchmakingService.allocate('q_idem_abort', 1)
    local ticketId = allocated[1].ticketId

    local ok1, _ = MatchmakingService.abortHandoff(ticketId)
    assertTrue(ok1, 'first abort succeeds')

    local ok2, err2 = MatchmakingService.abortHandoff(ticketId)
    assertTrue(ok2 == false or ok2 == nil, 'second abort fails')
end)

--============================================
--  Summary
--============================================

print(string.format('MatchmakingService regression: %d passed, %d failed', passed, failed))
if failed > 0 then
    error(
        string.format('MatchmakingService regression FAILED: %d passed, %d failed', passed, failed)
    )
end

return { passed = passed, failed = failed }
