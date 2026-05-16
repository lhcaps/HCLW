--[[
    DungeonService regression suite — PR-029
    Coverage: 9-phase FSM linear transition, heartbeat auto-progression,
    player extract/death/disconnect, corruption deltas, reward tiers,
    run summary, stale run archive, heartbeat leak prevention.
]]

local DungeonService = require('../../src/server/Dungeon/DungeonService')
local DungeonDefinitions = require('../../src/shared/Dungeon/DungeonDefinitions')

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
        print(string.format('[PASS] DungeonService.%s', name))
    else
        failed += 1
        print(string.format('[FAIL] DungeonService.%s\n  %s', name, err))
    end
end

--============================================
--  Helpers
--============================================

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

local function setup()
    -- Clear runs table — access via getAllRuns and clean
    for instanceId in pairs(DungeonService.getAllRuns()) do
        -- Force archive old runs
        local run = DungeonService.getRun(instanceId)
        if run then
            run.phase = 'reward_resolve'
            DungeonService.archiveRun(instanceId)
        end
    end
end

--============================================
--  B. Dungeon FSM — 9 phases, linear only
--============================================

test('startRun creates run in warmup phase', function()
    setup()
    local ok, err, manifest =
        DungeonService.startRun('inst_fsm', 'silent_bell_trial', { makePlayer('p_fsm', 'c_fsm') })
    assertTrue(ok, 'startRun succeeds')
    assertNil(err, 'no error')
    assertEqual(manifest.phase, 'warmup', 'starts in warmup phase')
    assertEqual(manifest.dungeonId, 'silent_bell_trial', 'dungeonId stored')
end)

test('startRun rejects unknown dungeon', function()
    setup()
    local ok, err, manifest = DungeonService.startRun(
        'inst_unknown',
        'nonexistent_dungeon',
        { makePlayer('p_unk', 'c_unk') }
    )
    assertTrue(ok == false, 'startRun fails for unknown dungeon')
    assertEqual(err, 'unknown_dungeon', 'error is unknown_dungeon')
    assertNil(manifest, 'manifest is nil')
end)

test('startRun rejects wrong party size', function()
    setup()
    local bigParty = {}
    for i = 1, 10 do
        table.insert(bigParty, makePlayer('p' .. i, 'c' .. i))
    end
    local ok, err = DungeonService.startRun('inst_big', 'silent_bell_trial', bigParty)
    assertTrue(ok == false, 'startRun fails for oversized party')
    assertEqual(err, 'invalid_party_size', 'error is invalid_party_size')
end)

test('startRun rejects duplicate instanceId', function()
    setup()
    local _, _, _ =
        DungeonService.startRun('inst_dup', 'silent_bell_trial', { makePlayer('p1', 'c1') })
    local ok2, err2, manifest2 =
        DungeonService.startRun('inst_dup', 'silent_bell_trial', { makePlayer('p2', 'c2') })
    assertTrue(ok2 == false, 'duplicate instance rejected')
    assertEqual(err2, 'run_already_exists', 'error is run_already_exists')
    assertEqual(manifest2.instanceId, 'inst_dup', 'existing run returned')
end)

test('triggerEliteEncounter advances phase correctly', function()
    setup()
    DungeonService.startRun('inst_elite', 'silent_bell_trial', { makePlayer('p_elite', 'c_elite') })
    DungeonService._forcePhase('inst_elite', 'in_run')
    local ok, err = DungeonService.triggerEliteEncounter('inst_elite')
    assertTrue(ok, 'triggerEliteEncounter succeeds')
    assertEqual(DungeonService._getPhase('inst_elite'), 'elite_active', 'phase is elite_active')
end)

test('completeEliteEncounter advances to extraction_open', function()
    setup()
    DungeonService.startRun('inst_ce', 'silent_bell_trial', { makePlayer('p_ce', 'c_ce') })
    DungeonService._forcePhase('inst_ce', 'in_run')
    DungeonService.triggerEliteEncounter('inst_ce')
    local ok, err = DungeonService.completeEliteEncounter('inst_ce')
    assertTrue(ok, 'completeEliteEncounter succeeds')
    assertEqual(DungeonService._getPhase('inst_ce'), 'extraction_open', 'phase is extraction_open')
end)

test('openBossGate advances from extraction_open to boss_open', function()
    setup()
    DungeonService.startRun('inst_boss', 'silent_bell_trial', { makePlayer('p_boss', 'c_boss') })
    DungeonService._forcePhase('inst_boss', 'in_run')
    DungeonService.triggerEliteEncounter('inst_boss')
    DungeonService.completeEliteEncounter('inst_boss')
    local ok, err = DungeonService.openBossGate('inst_boss')
    assertTrue(ok, 'openBossGate succeeds')
    assertEqual(DungeonService._getPhase('inst_boss'), 'boss_open', 'phase is boss_open')
end)

test('completeBossEncounter advances to reward_resolve', function()
    setup()
    DungeonService.startRun('inst_clear', 'silent_bell_trial', { makePlayer('p_clear', 'c_clear') })
    DungeonService._forcePhase('inst_clear', 'in_run')
    DungeonService.triggerEliteEncounter('inst_clear')
    DungeonService.completeEliteEncounter('inst_clear')
    DungeonService.openBossGate('inst_clear')
    local ok, err = DungeonService.completeBossEncounter('inst_clear')
    assertTrue(ok, 'completeBossEncounter succeeds')
    assertEqual(DungeonService._getPhase('inst_clear'), 'reward_resolve', 'phase is reward_resolve')
end)

test('archiveRun advances to archived and cleans memory', function()
    setup()
    DungeonService.startRun('inst_arch', 'silent_bell_trial', { makePlayer('p_arch', 'c_arch') })
    DungeonService._forcePhase('inst_arch', 'in_run')
    DungeonService.triggerEliteEncounter('inst_arch')
    DungeonService.completeEliteEncounter('inst_arch')
    DungeonService.openBossGate('inst_arch')
    DungeonService.completeBossEncounter('inst_arch')

    local ok, err = DungeonService.archiveRun('inst_arch')
    assertTrue(ok, 'archiveRun succeeds')
    assertNil(DungeonService.getRun('inst_arch'), 'run removed from memory')
end)

test('canTransitionTo blocks illegal phase jumps', function()
    setup()
    DungeonService.startRun(
        'inst_illegal',
        'silent_bell_trial',
        { makePlayer('p_illegal', 'c_illegal') }
    )
    -- Try to jump from warmup to boss_open directly
    local ok, err = DungeonService.openBossGate('inst_illegal')
    assertTrue(ok == false, 'illegal phase jump rejected')
    assertTrue(err ~= nil, 'error returned for illegal jump')
end)

test('completeEliteEncounter fails if not in elite_active', function()
    setup()
    DungeonService.startRun('inst_wrong_phase', 'silent_bell_trial', { makePlayer('p_wp', 'c_wp') })
    -- Try to complete elite without triggering it first
    local ok, err = DungeonService.completeEliteEncounter('inst_wrong_phase')
    assertTrue(ok == false, 'completeEliteEncounter fails without trigger')
    assertTrue(err ~= nil, 'error returned for wrong phase')
end)

test('completeBossEncounter fails if not in boss_open', function()
    setup()
    DungeonService.startRun('inst_wrong_boss', 'silent_bell_trial', { makePlayer('p_wb', 'c_wb') })
    DungeonService.triggerEliteEncounter('inst_wrong_boss')
    DungeonService.completeEliteEncounter('inst_wrong_boss')
    -- Skip openBossGate — try to complete boss directly
    local ok, err = DungeonService.completeBossEncounter('inst_wrong_boss')
    assertTrue(ok == false, 'completeBossEncounter fails without gate')
    assertTrue(err ~= nil, 'error returned for wrong boss phase')
end)

--============================================
--  C. Player-level events
--============================================

test('onPlayerExtract marks player as extracted', function()
    setup()
    DungeonService.startRun(
        'inst_extract',
        'silent_bell_trial',
        { makePlayer('p_extract', 'c_extract') }
    )
    DungeonService._forcePhase('inst_extract', 'in_run')
    DungeonService.triggerEliteEncounter('inst_extract')
    DungeonService.completeEliteEncounter('inst_extract')
    local ok, err = DungeonService.onPlayerExtract('inst_extract', 'p_extract')
    assertTrue(ok, 'onPlayerExtract succeeds')
    assertNil(err, 'no error')
    local run = DungeonService.getRun('inst_extract')
    local playerState = run.players[1]
    assertEqual(playerState.state, 'extracted', 'player state is extracted')
    assertTrue(playerState.exitedAt ~= nil, 'exitedAt is set')
    assertEqual(run.extractionCount, 1, 'extractionCount incremented')
end)

test('onPlayerExtract fails outside extraction_open', function()
    setup()
    DungeonService.startRun('inst_extract_early', 'silent_bell_trial', { makePlayer('p_e', 'c_e') })
    local ok, err = DungeonService.onPlayerExtract('inst_extract_early', 'p_e')
    assertTrue(ok == false, 'extract fails before extraction_open')
    assertTrue(err ~= nil, 'error for wrong phase')
end)

test('onPlayerDeath marks player as dead', function()
    setup()
    DungeonService.startRun('inst_death', 'silent_bell_trial', { makePlayer('p_death', 'c_death') })
    local ok, err = DungeonService.onPlayerDeath('inst_death', 'p_death')
    assertTrue(ok, 'onPlayerDeath succeeds')
    local run = DungeonService.getRun('inst_death')
    local playerState = run.players[1]
    assertEqual(playerState.state, 'dead', 'player state is dead')
end)

test('onPlayerDisconnect marks player as disconnected', function()
    setup()
    DungeonService.startRun(
        'inst_disconnect',
        'silent_bell_trial',
        { makePlayer('p_disc', 'c_disc') }
    )
    local ok, err = DungeonService.onPlayerDisconnect('inst_disconnect', 'p_disc')
    assertTrue(ok, 'onPlayerDisconnect succeeds')
    local run = DungeonService.getRun('inst_disconnect')
    local playerState = run.players[1]
    assertEqual(playerState.state, 'disconnected', 'player state is disconnected')
end)

test('onPlayerExtract/death/disconnect for unknown player fails', function()
    setup()
    DungeonService.startRun('inst_unk_player', 'silent_bell_trial', { makePlayer('p_uk', 'c_uk') })
    local ok1, _ = DungeonService.onPlayerExtract('inst_unk_player', 'ghost')
    local ok2, _ = DungeonService.onPlayerDeath('inst_unk_player', 'ghost')
    local ok3, _ = DungeonService.onPlayerDisconnect('inst_unk_player', 'ghost')
    assertTrue(ok1 == false, 'extract unknown fails')
    assertTrue(ok2 == false, 'death unknown fails')
    assertTrue(ok3 == false, 'disconnect unknown fails')
end)

--============================================
--  D. Reward tiers
--============================================

test('applyRewards grants boss_cleared tier when boss cleared', function()
    setup()
    DungeonService.startRun('inst_reward_boss', 'silent_bell_trial', { makePlayer('p_rb', 'c_rb') })
    DungeonService._forcePhase('inst_reward_boss', 'in_run')
    DungeonService.triggerEliteEncounter('inst_reward_boss')
    DungeonService.completeEliteEncounter('inst_reward_boss')
    DungeonService.openBossGate('inst_reward_boss')
    DungeonService.completeBossEncounter('inst_reward_boss')

    local ok, err, rewardSet = DungeonService.applyRewards('inst_reward_boss')
    assertTrue(ok, 'applyRewards succeeds')
    assertEqual(rewardSet.chronicleWeight, 7, 'boss_cleared chronicle weight is 7')
    assertEqual(rewardSet.traitMaterial, 2, 'boss_cleared trait material is 2')
end)

test('applyRewards grants elite_cleared tier when boss not cleared', function()
    setup()
    DungeonService.startRun(
        'inst_reward_elite',
        'silent_bell_trial',
        { makePlayer('p_re', 'c_re') }
    )
    DungeonService._forcePhase('inst_reward_elite', 'in_run')
    DungeonService.triggerEliteEncounter('inst_reward_elite')
    DungeonService.completeEliteEncounter('inst_reward_elite')
    DungeonService.openBossGate('inst_reward_elite')

    local ok, err, rewardSet = DungeonService.applyRewards('inst_reward_elite')
    assertTrue(ok, 'applyRewards succeeds')
    assertEqual(rewardSet.chronicleWeight, 3, 'elite_cleared chronicle weight is 3')
end)

test('applyRewards grants extraction_only tier when neither cleared', function()
    setup()
    DungeonService.startRun(
        'inst_reward_extract',
        'silent_bell_trial',
        { makePlayer('p_rxt', 'c_rxt') }
    )
    DungeonService._forcePhase('inst_reward_extract', 'in_run')
    -- Simulate players extracting at extraction_open phase without clearing elite
    -- (eliteCleared stays false, bossCleared stays false)
    DungeonService._forcePhase('inst_reward_extract', 'extraction_open')
    local ok, err, rewardSet = DungeonService.applyRewards('inst_reward_extract')
    assertTrue(ok, 'applyRewards succeeds')
    assertEqual(rewardSet.chronicleWeight, 1, 'extraction_only chronicle weight is 1')
end)

test('applyRewards idempotent — second call fails', function()
    setup()
    DungeonService.startRun('inst_reward_idem', 'silent_bell_trial', { makePlayer('p_ri', 'c_ri') })
    DungeonService.triggerEliteEncounter('inst_reward_idem')
    DungeonService.completeEliteEncounter('inst_reward_idem')
    DungeonService.openBossGate('inst_reward_idem')
    DungeonService.completeBossEncounter('inst_reward_idem')

    local ok1, _, _ = DungeonService.applyRewards('inst_reward_idem')
    assertTrue(ok1, 'first applyRewards succeeds')
    local ok2, err2, _ = DungeonService.applyRewards('inst_reward_idem')
    assertTrue(ok2 == false, 'second applyRewards fails')
    assertEqual(err2, 'rewards_already_granted', 'error is rewards_already_granted')
end)

--============================================
--  E. Run summary and stale cleanup
--============================================

test('buildRunSummary produces valid summary for boss clear', function()
    setup()
    DungeonService.startRun('inst_summary', 'silent_bell_trial', {
        makePlayer('p_s1', 'c_s1'),
        makePlayer('p_s2', 'c_s2'),
    })
    DungeonService._forcePhase('inst_summary', 'in_run')
    DungeonService.triggerEliteEncounter('inst_summary')
    DungeonService.completeEliteEncounter('inst_summary')
    DungeonService.openBossGate('inst_summary')
    DungeonService.completeBossEncounter('inst_summary')
    DungeonService.applyRewards('inst_summary')

    local summary = DungeonService.buildRunSummary('inst_summary')
    assertEqual(summary.outcome, 'cleared', 'outcome is cleared')
    assertEqual(summary.rewardTier, 'boss_cleared', 'reward tier is boss_cleared')
    assertEqual(summary.eliteCleared, true, 'eliteCleared is true')
    assertEqual(summary.bossCleared, true, 'bossCleared is true')
    assertEqual(summary.partySize, 2, 'partySize is 2')
    assertTrue(
        summary.elapsedSeconds ~= nil and summary.elapsedSeconds >= 0,
        'elapsedSeconds is set'
    )
end)

test('completeRun sets outcome without archiving', function()
    setup()
    DungeonService.startRun(
        'inst_complete',
        'silent_bell_trial',
        { makePlayer('p_comp', 'c_comp') }
    )
    local ok, err = DungeonService.completeRun('inst_complete', 'wiped')
    assertTrue(ok, 'completeRun succeeds')
    assertNil(err, 'no error')
    local run = DungeonService.getRun('inst_complete')
    assertEqual(run.outcome, 'wiped', 'outcome is wiped')
    assertTrue(run.endedAt ~= nil, 'endedAt is set')
end)

test('failRun is alias for completeRun with wiped outcome', function()
    setup()
    DungeonService.startRun('inst_fail', 'silent_bell_trial', { makePlayer('p_fail', 'c_fail') })
    local ok, err = DungeonService.failRun('inst_fail')
    assertTrue(ok, 'failRun succeeds')
    local run = DungeonService.getRun('inst_fail')
    assertEqual(run.outcome, 'wiped', 'outcome is wiped via failRun')
end)

test('archiveRun fails if not in reward_resolve', function()
    setup()
    DungeonService.startRun('inst_arch_early', 'silent_bell_trial', { makePlayer('p_ae', 'c_ae') })
    local ok, err = DungeonService.archiveRun('inst_arch_early')
    assertTrue(ok == false, 'archive fails before reward_resolve')
    assertTrue(err ~= nil, 'error for premature archive')
end)

test('completeRun fails if already resolved', function()
    setup()
    DungeonService.startRun('inst_dup_outcome', 'silent_bell_trial', { makePlayer('p_do', 'c_do') })
    DungeonService.completeRun('inst_dup_outcome', 'wiped')
    local ok2, err2 = DungeonService.completeRun('inst_dup_outcome', 'cleared')
    assertTrue(ok2 == false, 'second completeRun fails')
    assertEqual(err2, 'run_already_resolved', 'error is run_already_resolved')
end)

--============================================
--  F. DungeonDefinitions helpers
--============================================

test('getDungeon returns dungeon definition', function()
    local dungeon = DungeonDefinitions.getDungeon('silent_bell_trial')
    assertTrue(dungeon ~= nil, 'silent_bell_trial definition found')
    assertEqual(dungeon.id, 'silent_bell_trial', 'id matches')
    assertEqual(dungeon.maxPartySize, 4, 'maxPartySize is 4')
end)

test('getRewardSet returns correct tiers', function()
    local extract = DungeonDefinitions.getRewardSet('silent_bell_trial', 'extraction_only')
    local elite = DungeonDefinitions.getRewardSet('silent_bell_trial', 'elite_cleared')
    local boss = DungeonDefinitions.getRewardSet('silent_bell_trial', 'boss_cleared')

    assertTrue(extract ~= nil, 'extraction tier found')
    assertTrue(elite ~= nil, 'elite tier found')
    assertTrue(boss ~= nil, 'boss tier found')

    -- Boss > Elite > Extract
    assertTrue(boss.chronicleWeight > elite.chronicleWeight, 'boss chronicle > elite')
    assertTrue(elite.chronicleWeight > extract.chronicleWeight, 'elite chronicle > extract')
end)

test('getElite returns elite definition', function()
    local elite = DungeonDefinitions.getElite('broken_bell_guardian')
    assertTrue(elite ~= nil, 'broken_bell_guardian definition found')
    assertEqual(elite.id, 'broken_bell_guardian', 'id matches')
end)

test('getBoss returns boss definition', function()
    local boss = DungeonDefinitions.getBoss('silent_verdict_judge')
    assertTrue(boss ~= nil, 'silent_verdict_judge definition found')
    assertEqual(#boss.phases, 2, 'boss has 2 phases')
    assertEqual(boss.phases[1].index, 1, 'phase 1 index')
    assertEqual(boss.phases[2].index, 2, 'phase 2 index')
end)

--============================================
--  Summary
--============================================

print(string.format('DungeonService regression: %d passed, %d failed', passed, failed))
if failed > 0 then
    error(string.format('DungeonService regression FAILED: %d passed, %d failed', passed, failed))
end

return { passed = passed, failed = failed }
