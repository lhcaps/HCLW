--[[
    Cross-system smoke suite — PR-029
    Coverage: full-chain scenarios across Matchmaking → Dungeon → Boss,
    idempotency checks, failure paths, summary snapshot validation.
]]

local MatchmakingService = require('../../src/server/Matchmaking/MatchmakingService')
local DungeonService = require('../../src/server/Dungeon/DungeonService')
local BossEncounter = require('../../src/server/Dungeon/BossEncounter')
local CorruptionService = require('../../src/server/Progression/CorruptionService')
local TelemetryService = require('../../src/server/Services/TelemetryService')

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
        print(string.format('[PASS] Smoke.%s', name))
    else
        failed += 1
        print(string.format('[FAIL] Smoke.%s\n  %s', name, err))
    end
end

local function makePlayer(playerId, charId)
    return {
        playerId = playerId,
        characterId = charId,
        classId = 'vanguard',
        lineageId = 'human',
        traitIds = { 'iron_breath' },
        weaponId = 'sword_basic',
        corruptionEntry = 0,
        state = 'in_run',
        enteredAt = os.time(),
        exitedAt = nil,
    }
end

local function resetAll()
    MatchmakingService.clearAll()
    TelemetryService.clear()
    for instanceId in pairs(DungeonService.getAllRuns()) do
        local run = DungeonService.getRun(instanceId)
        if run then
            run.phase = 'reward_resolve'
            DungeonService.archiveRun(instanceId)
        end
    end
    BossEncounter.cleanupAllSessions()
end

--============================================
--  Smoke Path 1: enqueue → allocate → startRun → elite → extract
--============================================

test('smoke_path_extract: full extraction flow', function()
    resetAll()

    -- 1. Enqueue two players
    local t1, _ = MatchmakingService.enqueue('q_extract', 'alice', 'ap-southeast', nil, 'snap_v1')
    local t2, _ = MatchmakingService.enqueue('q_extract', 'bob', 'ap-southeast', nil, 'snap_v1')
    assertTrue(t1 ~= nil and t2 ~= nil, 'both players enqueued')

    -- 2. Allocate
    local allocated, allocErr = MatchmakingService.allocate('q_extract', 2)
    assertEqual(#allocated, 2, 'two tickets allocated')
    assertNil(allocErr, 'no allocation error')

    -- 3. Confirm handoff
    local h1, _ = MatchmakingService.confirmHandoff(allocated[1].ticketId)
    local h2, _ = MatchmakingService.confirmHandoff(allocated[2].ticketId)
    assertTrue(h1 and h2, 'both handoffs confirmed')

    -- 4. Start dungeon run
    local started, errStart, manifest = DungeonService.startRun(
        'smoke_inst_extract',
        'silent_bell_trial',
        { makePlayer('alice', 'char_alice'), makePlayer('bob', 'char_bob') }
    )
    assertTrue(started, 'dungeon run started')
    assertEqual(manifest.phase, 'warmup', 'starts in warmup')

    -- 5. Simulate time passing — warmup auto-transitions to in_run via heartbeat tick
    -- Then directly advance to extraction_open (skip elite and boss)
    -- eliteCleared stays false so reward tier is extraction_only
    DungeonService._forcePhase('smoke_inst_extract', 'in_run')
    DungeonService._forcePhase('smoke_inst_extract', 'extraction_open')

    -- 6. Both players extract
    local ext1, _ = DungeonService.onPlayerExtract('smoke_inst_extract', 'alice')
    local ext2, _ = DungeonService.onPlayerExtract('smoke_inst_extract', 'bob')
    assertTrue(ext1 and ext2, 'both players extracted')

    -- 7. Complete run
    local runOk, _ = DungeonService.completeRun('smoke_inst_extract', 'extracted')
    assertTrue(runOk, 'run completed')

    -- 8. Apply rewards
    local rewardOk, _, rewardSet = DungeonService.applyRewards('smoke_inst_extract')
    assertTrue(rewardOk, 'rewards applied')
    assertEqual(rewardSet.chronicleWeight, 1, 'extraction reward is 1 chronicle')
end)

--============================================
--  Smoke Path 2: full boss clear flow
--============================================

test('smoke_path_boss_clear: full dungeon boss clear', function()
    resetAll()

    local instanceId = 'smoke_inst_boss_clear'

    -- Setup: enqueue → allocate → start
    MatchmakingService.enqueue('q_boss_clear', 'carol', 'ap-southeast')
    local allocated, _ = MatchmakingService.allocate('q_boss_clear', 1)
    MatchmakingService.confirmHandoff(allocated[1].ticketId)

    local _, _, manifest = DungeonService.startRun(
        instanceId,
        'silent_bell_trial',
        { makePlayer('carol', 'char_carol') }
    )
    assertEqual(manifest.phase, 'warmup', 'starts warmup')

    -- 5. Advance through phases
    DungeonService._forcePhase(instanceId, 'in_run')
    DungeonService.triggerEliteEncounter(instanceId)
    assertEqual(DungeonService._getPhase(instanceId), 'elite_active', 'elite active')

    DungeonService.completeEliteEncounter(instanceId)
    assertEqual(DungeonService._getPhase(instanceId), 'extraction_open', 'extraction open')

    DungeonService.openBossGate(instanceId)
    assertEqual(DungeonService._getPhase(instanceId), 'boss_open', 'boss open')

    -- Boss encounter
    local bossOk, _ =
        BossEncounter.createSession('boss_sess_clear', instanceId, 'silent_verdict_judge', 1000)
    assertTrue(bossOk, 'boss session created')

    BossEncounter.startEncounter('boss_sess_clear')
    BossEncounter.enterPhase1('boss_sess_clear')
    BossEncounter.applyDamage('boss_sess_clear', 450, 'carol')
    BossEncounter.triggerPhaseTransition('boss_sess_clear')
    BossEncounter.enterPhase2('boss_sess_clear')
    BossEncounter.applyDamage('boss_sess_clear', 550, 'carol')
    BossEncounter.onBossDefeated('boss_sess_clear')

    local bossSession = BossEncounter.getSession('boss_sess_clear')
    assertEqual(bossSession.state, 'defeated', 'boss defeated')

    -- Dungeon completes
    local completeOk, _ = DungeonService.completeBossEncounter(instanceId)
    assertTrue(completeOk, 'boss encounter completed in dungeon')

    local rewardOk, _, rewardSet = DungeonService.applyRewards(instanceId)
    assertTrue(rewardOk, 'boss clear rewards applied')
    assertEqual(rewardSet.chronicleWeight, 7, 'boss clear chronicle weight is 7')
    assertEqual(rewardSet.traitMaterial, 2, 'boss clear trait material is 2')

    -- Summary
    local summary = DungeonService.buildRunSummary(instanceId)
    assertEqual(summary.outcome, 'cleared', 'run outcome is cleared')
    assertEqual(summary.rewardTier, 'boss_cleared', 'reward tier is boss_cleared')
    assertEqual(summary.bossCleared, true, 'bossCleared is true')
    assertEqual(summary.eliteCleared, true, 'eliteCleared is true')
end)

--============================================
--  Smoke Path 3: failure / wipe flow
--============================================

test('smoke_path_wipe: death during dungeon → archive with summary', function()
    resetAll()

    local instanceId = 'smoke_inst_wipe'

    local _, _, manifest = DungeonService.startRun(
        instanceId,
        'silent_bell_trial',
        { makePlayer('dave', 'char_dave'), makePlayer('eve', 'char_eve') }
    )
    assertEqual(manifest.phase, 'warmup', 'starts warmup')

    -- Advance to extraction_open phase
    DungeonService._forcePhase(instanceId, 'extraction_open')

    -- Player dies during in_run phase (state updated even if phase already advanced)
    DungeonService.onPlayerDeath(instanceId, 'dave')
    local run = DungeonService.getRun(instanceId)
    local daveState = run.players[1]
    assertEqual(daveState.state, 'dead', 'dave is dead')

    -- Remaining player extracts
    local extOk, _ = DungeonService.onPlayerExtract(instanceId, 'eve')
    assertTrue(extOk, 'eve can extract in extraction_open phase')
    assertEqual(run.extractionCount, 1, 'one extraction')

    -- Run fails
    local failOk, _ = DungeonService.completeRun(instanceId, 'wiped')
    assertTrue(failOk, 'run failed')

    local rewardOk, _, rewardSet = DungeonService.applyRewards(instanceId)
    assertTrue(rewardOk, 'rewards applied for partial run')
    assertEqual(rewardSet.chronicleWeight, 1, 'extraction-only chronicle weight')

    -- Summary
    local summary = DungeonService.buildRunSummary(instanceId)
    assertEqual(summary.outcome, 'wiped', 'outcome is wiped')
    assertTrue(#summary.deadPlayers > 0, 'has dead players in summary')
    assertTrue(#summary.alivePlayers > 0, 'has alive players in summary')
end)

--============================================
--  Smoke Path 4: failure with disconnect
--============================================

test('smoke_path_disconnect: player disconnect mid-run is tracked', function()
    resetAll()

    local instanceId = 'smoke_inst_disc'

    DungeonService.startRun(
        instanceId,
        'silent_bell_trial',
        { makePlayer('frank', 'char_frank'), makePlayer('grace', 'char_grace') }
    )

    DungeonService.onPlayerDisconnect(instanceId, 'frank')
    local run = DungeonService.getRun(instanceId)
    local frankState = run.players[1]
    assertEqual(frankState.state, 'disconnected', 'frank is disconnected')

    -- grace continues
    DungeonService._forcePhase(instanceId, 'in_run')
    DungeonService.triggerEliteEncounter(instanceId)
    DungeonService.completeEliteEncounter(instanceId)
    DungeonService.onPlayerExtract(instanceId, 'grace')

    DungeonService.completeRun(instanceId, 'partial')
    local summary = DungeonService.buildRunSummary(instanceId)
    assertEqual(summary.outcome, 'partial', 'outcome is partial')
end)

--============================================
--  Smoke Path 5: idempotency — no double reward/archive
--============================================

test('smoke_idempotent_rewards: archive/reward not applied twice', function()
    resetAll()

    local instanceId = 'smoke_inst_idem'

    DungeonService.startRun(instanceId, 'silent_bell_trial', { makePlayer('henry', 'char_henry') })
    DungeonService._forcePhase(instanceId, 'in_run')
    DungeonService.triggerEliteEncounter(instanceId)
    DungeonService.completeEliteEncounter(instanceId)
    -- eliteCleared is set by completeEliteEncounter
    -- bossCleared stays false
    DungeonService._forcePhase(instanceId, 'reward_resolve')

    -- First reward
    local ok1, err1, _ = DungeonService.applyRewards(instanceId)
    assertTrue(ok1, 'first reward apply succeeds')

    -- Second reward attempt
    local ok2, err2, _ = DungeonService.applyRewards(instanceId)
    assertTrue(ok2 == false, 'second reward apply fails')
    assertEqual(err2, 'rewards_already_granted', 'error is rewards_already_granted')
end)

test('smoke_idempotent_archive: archive not applied twice', function()
    resetAll()

    local instanceId = 'smoke_inst_arch'

    DungeonService.startRun(instanceId, 'silent_bell_trial', { makePlayer('iris', 'char_iris') })
    DungeonService._forcePhase(instanceId, 'in_run')
    DungeonService.triggerEliteEncounter(instanceId)
    DungeonService.completeEliteEncounter(instanceId)
    DungeonService.openBossGate(instanceId)
    -- Skip dungeon boss completion — boss encounter is separate.
    -- Force phase to reward_resolve so archiveRun can be tested.
    DungeonService._forcePhase(instanceId, 'reward_resolve')

    -- First archive
    local ok1, err1 = DungeonService.archiveRun(instanceId)
    assertTrue(ok1, 'first archive succeeds')
    assertNil(err1, 'no error on first archive')

    -- Second archive attempt
    local ok2, err2 = DungeonService.archiveRun(instanceId)
    assertTrue(ok2 == false, 'second archive fails')
    assertTrue(err2 ~= nil, 'error for double archive')
end)

--============================================
--  Smoke Path 6: boss idempotency
--============================================

test('smoke_boss_idempotent_defeat: onBossDefeated fails second time', function()
    resetAll()

    local instanceId = 'smoke_boss_idem'

    DungeonService.startRun(instanceId, 'silent_bell_trial', { makePlayer('jack', 'char_jack') })
    DungeonService.triggerEliteEncounter(instanceId)
    DungeonService.completeEliteEncounter(instanceId)
    DungeonService.openBossGate(instanceId)

    BossEncounter.createSession('boss_sess_idem', instanceId, 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('boss_sess_idem')
    BossEncounter.enterPhase1('boss_sess_idem')
    BossEncounter.triggerPhaseTransition('boss_sess_idem')
    BossEncounter.enterPhase2('boss_sess_idem')

    local ok1, _ = BossEncounter.onBossDefeated('boss_sess_idem')
    assertTrue(ok1, 'first defeat succeeds')

    local ok2, err2 = BossEncounter.onBossDefeated('boss_sess_idem')
    assertTrue(ok2 == false, 'second defeat fails')
    assertTrue(err2 ~= nil, 'error for double defeat')
end)

--============================================
--  Smoke Path 7: encounter summary snapshot
--============================================

test('smoke_encounter_summary_snapshot: summary captures all required fields', function()
    resetAll()

    BossEncounter.createSession('boss_snap', 'snap_inst', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('boss_snap')
    BossEncounter.enterPhase1('boss_snap')
    BossEncounter.onEarlyParryAttempt('boss_snap')
    BossEncounter.onSuccessfulParry('boss_snap', 'alice')
    BossEncounter.applyDamage('boss_snap', 300, 'alice')
    BossEncounter.triggerPhaseTransition('boss_snap')
    BossEncounter.enterPhase2('boss_snap')
    BossEncounter.onGreedPunishDeath('boss_snap')
    BossEncounter.applyDamage('boss_snap', 700, 'bob')
    BossEncounter.onBossDefeated('boss_snap')

    local summary = BossEncounter.buildEncounterSummary('boss_snap')
    assertTrue(summary ~= nil, 'summary is not nil')
    assertEqual(summary.outcome, 'cleared', 'outcome is cleared')
    assertTrue(summary.totalDamageReceived > 0, 'totalDamageReceived is positive')
    assertTrue(summary.phase1DurationSeconds >= 0, 'phase1 duration is set')
    assertTrue(summary.phase2DurationSeconds >= 0, 'phase2 duration is set')
    assertTrue(summary.earlyParryAttempts > 0, 'earlyParryAttempts recorded')
    assertTrue(summary.greedPunishDeaths >= 0, 'greedPunishDeaths recorded')
    assertTrue(summary.playerParryAccuracy['alice'] ~= nil, 'alice parry accuracy is tracked')
end)

--============================================
--  Summary
--============================================

print(string.format('Cross-system smoke: %d passed, %d failed', passed, failed))
if failed > 0 then
    error(string.format('Cross-system smoke FAILED: %d passed, %d failed', passed, failed))
end

return { passed = passed, failed = failed }
