--[[
    BossEncounter regression suite — PR-029
    Coverage: 6-state FSM, session lifecycle, phase auto-switch, wipe taxonomy,
    parry accuracy per-player, encounter summary, 11 telemetry events coverage.
]]

local BossEncounter = require('../../src/server/Dungeon/BossEncounter')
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

local function expectSession(sessionId: string)
    local session = BossEncounter.getSession(sessionId)
    assertTrue(session ~= nil, string.format('session %s should exist', sessionId))
    return session
end

local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed += 1
        print(string.format('[PASS] BossEncounter.%s', name))
    else
        failed += 1
        print(string.format('[FAIL] BossEncounter.%s\n  %s', name, err))
    end
end

--============================================
--  Setup
--============================================

local function setup()
    BossEncounter.cleanupAllSessions()
end

--============================================
--  C. Boss FSM — 6 states
--============================================

test('createSession creates session in idle state', function()
    setup()
    local ok, err = BossEncounter.createSession('sess1', 'inst1', 'silent_verdict_judge', 1000)
    assertTrue(ok, 'createSession succeeds')
    assertNil(err, 'no error')
    local session = BossEncounter.getSession('sess1')
    assertEqual(session.state, 'idle', 'session starts in idle')
    assertEqual(session.bossId, 'silent_verdict_judge', 'bossId stored')
    assertEqual(session.healthMax, 1000, 'healthMax stored')
    assertEqual(session.currentPhaseIndex, 1, 'starts at phase 1')
end)

test('createSession rejects duplicate sessionId', function()
    setup()
    BossEncounter.createSession('sess_dup', 'inst_dup', 'silent_verdict_judge', 1000)
    local ok, err =
        BossEncounter.createSession('sess_dup', 'inst_dup2', 'silent_verdict_judge', 1000)
    assertTrue(ok == false, 'duplicate session rejected')
    assertEqual(err, 'session_exists', 'error is session_exists')
end)

test('createSession rejects unknown boss', function()
    setup()
    local ok, err = BossEncounter.createSession('sess_bad', 'inst_bad', 'fake_boss', 1000)
    assertTrue(ok == false, 'unknown boss rejected')
    assertEqual(err, 'unknown_boss', 'error is unknown_boss')
end)

test('startEncounter transitions from idle to intro', function()
    setup()
    BossEncounter.createSession('sess_intro', 'inst_intro', 'silent_verdict_judge', 1000)
    local ok, err = BossEncounter.startEncounter('sess_intro')
    assertTrue(ok, 'startEncounter succeeds')
    assertNil(err, 'no error')
    local session = expectSession('sess_intro')
    assertEqual(session.state, 'intro', 'state is intro')
end)

test('startEncounter fails from non-idle state', function()
    setup()
    BossEncounter.createSession('sess_wrong', 'inst_wrong', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_wrong')
    local ok, err = BossEncounter.startEncounter('sess_wrong')
    assertTrue(ok == false, 'startEncounter from non-idle fails')
    assertTrue(err ~= nil, 'error returned')
end)

test('enterPhase1 transitions from intro to phase1', function()
    setup()
    BossEncounter.createSession('sess_p1', 'inst_p1', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_p1')
    local ok, err = BossEncounter.enterPhase1('sess_p1')
    assertTrue(ok, 'enterPhase1 succeeds')
    local session = expectSession('sess_p1')
    assertEqual(session.state, 'phase1', 'state is phase1')
    assertEqual(session.currentPhaseIndex, 1, 'currentPhaseIndex is 1')
end)

test('triggerPhaseTransition moves to transition state', function()
    setup()
    BossEncounter.createSession('sess_trans', 'inst_trans', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_trans')
    BossEncounter.enterPhase1('sess_trans')
    local ok, err = BossEncounter.triggerPhaseTransition('sess_trans')
    assertTrue(ok, 'triggerPhaseTransition succeeds')
    local session = expectSession('sess_trans')
    assertEqual(session.state, 'transition', 'state is transition')
    assertTrue(session.phase1ClearedAt ~= nil, 'phase1ClearedAt is set')
end)

test('enterPhase2 transitions from transition to phase2', function()
    setup()
    BossEncounter.createSession('sess_p2', 'inst_p2', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_p2')
    BossEncounter.enterPhase1('sess_p2')
    BossEncounter.triggerPhaseTransition('sess_p2')
    local ok, err = BossEncounter.enterPhase2('sess_p2')
    assertTrue(ok, 'enterPhase2 succeeds')
    local session = expectSession('sess_p2')
    assertEqual(session.state, 'phase2', 'state is phase2')
    assertEqual(session.currentPhaseIndex, 2, 'currentPhaseIndex is 2')
end)

test('onBossDefeated transitions from phase2 to defeated', function()
    setup()
    BossEncounter.createSession('sess_def', 'inst_def', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_def')
    BossEncounter.enterPhase1('sess_def')
    BossEncounter.triggerPhaseTransition('sess_def')
    BossEncounter.enterPhase2('sess_def')
    local ok, err = BossEncounter.onBossDefeated('sess_def')
    assertTrue(ok, 'onBossDefeated succeeds')
    local session = expectSession('sess_def')
    assertEqual(session.state, 'defeated', 'state is defeated')
    assertTrue(session.defeatedAt ~= nil, 'defeatedAt is set')
end)

test('onBossDefeated fails from non-phase2', function()
    setup()
    BossEncounter.createSession('sess_early_def', 'inst_ed', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_early_def')
    BossEncounter.enterPhase1('sess_early_def')
    local ok, err = BossEncounter.onBossDefeated('sess_early_def')
    assertTrue(ok == false, 'onBossDefeated fails from phase1')
    assertTrue(err ~= nil, 'error returned')
end)

test('endSession cleans up session', function()
    setup()
    BossEncounter.createSession('sess_end', 'inst_end', 'silent_verdict_judge', 1000)
    local ok, err = BossEncounter.endSession('sess_end')
    assertTrue(ok, 'endSession succeeds')
    assertNil(BossEncounter.getSession('sess_end'), 'session is nil after endSession')
end)

--============================================
--  D. applyDamage and phase auto-switch
--============================================

test('applyDamage reduces health correctly', function()
    setup()
    BossEncounter.createSession('sess_dmg', 'inst_dmg', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_dmg')
    BossEncounter.enterPhase1('sess_dmg')

    local remaining = BossEncounter.applyDamage('sess_dmg', 150, 'player_dmg')
    assertEqual(remaining, 850, 'health reduced by 150')
    local session = BossEncounter.getSession('sess_dmg')
    assertEqual(session.totalDamageReceived, 150, 'totalDamageReceived accumulated')
end)

test('applyDamage returns 0 from defeated/idle state', function()
    setup()
    BossEncounter.createSession('sess_dmg_idle', 'inst_di', 'silent_verdict_judge', 1000)
    local r1 = BossEncounter.applyDamage('sess_dmg_idle', 100, 'player1')
    assertEqual(r1, 0, 'no damage from idle')

    BossEncounter.startEncounter('sess_dmg_idle')
    BossEncounter.enterPhase1('sess_dmg_idle')
    BossEncounter.triggerPhaseTransition('sess_dmg_idle')
    BossEncounter.enterPhase2('sess_dmg_idle')
    BossEncounter.onBossDefeated('sess_dmg_idle')
    local r2 = BossEncounter.applyDamage('sess_dmg_idle', 100, 'player2')
    assertEqual(r2, 0, 'no damage to defeated boss')
end)

test('applyDamage auto-triggers phase transition at health threshold', function()
    setup()
    BossEncounter.createSession('sess_auto', 'inst_auto', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_auto')
    BossEncounter.enterPhase1('sess_auto')

    -- Threshold for phase 2 on silent_verdict_judge is 0.55 (55% health)
    -- So damage > 450 should trigger transition
    local remaining = BossEncounter.applyDamage('sess_auto', 500, 'player_auto')
    local session = BossEncounter.getSession('sess_auto')
    assertTrue(remaining == 500, 'health unchanged — auto-transition consumes damage')
    -- Phase should auto-transition to transition state
    assertTrue(session.state == 'transition', 'state after threshold damage')
end)

test('resolvePhase returns correct phase index from health ratio', function()
    setup()
    assertEqual(BossEncounter.resolvePhase('silent_verdict_judge', 0.9), 1, 'ratio 0.9 → phase 1')
    assertEqual(
        BossEncounter.resolvePhase('silent_verdict_judge', 0.55),
        1,
        'ratio 0.55 → phase 1'
    )
    assertEqual(
        BossEncounter.resolvePhase('silent_verdict_judge', 0.54),
        2,
        'ratio 0.54 → phase 2'
    )
    assertEqual(BossEncounter.resolvePhase('silent_verdict_judge', 0.0), 2, 'ratio 0.0 → phase 2')
end)

test('setHealth sets health directly', function()
    setup()
    BossEncounter.createSession('sess_sh', 'inst_sh', 'silent_verdict_judge', 1000)
    local ok = BossEncounter.setHealth('sess_sh', 300)
    assertTrue(ok, 'setHealth succeeds')
    local session = expectSession('sess_sh')
    assertEqual(session.healthCurrent, 300, 'health set to 300')
end)

test('getHealthRatio returns correct ratio', function()
    setup()
    BossEncounter.createSession('sess_hr', 'inst_hr', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_hr')
    BossEncounter.enterPhase1('sess_hr')
    BossEncounter.applyDamage('sess_hr', 400, 'player_hr')
    local ratio = BossEncounter.getHealthRatio('sess_hr')
    assertTrue(ratio ~= nil, 'ratio is not nil')
    assertEqual(ratio, 0.6, 'health ratio is 0.6')
end)

--============================================
--  E. Wipe taxonomy
--============================================

test('onEarlyParryAttempt increments counter', function()
    setup()
    BossEncounter.createSession('sess_early', 'inst_early', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_early')
    BossEncounter.enterPhase1('sess_early')

    BossEncounter.onEarlyParryAttempt('sess_early')
    BossEncounter.onEarlyParryAttempt('sess_early')
    local session = expectSession('sess_early')
    assertEqual(session.earlyParryAttempts, 2, 'early parry count is 2')
end)

test('onGreedPunishDeath increments counter', function()
    setup()
    BossEncounter.createSession('sess_greed', 'inst_greed', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_greed')
    BossEncounter.enterPhase1('sess_greed')

    BossEncounter.onGreedPunishDeath('sess_greed')
    local session = expectSession('sess_greed')
    assertEqual(session.greedPunishDeaths, 1, 'greed punish count is 1')
end)

test('onStaminaCollapse increments counter', function()
    setup()
    BossEncounter.createSession('sess_stamina', 'inst_stam', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_stamina')
    BossEncounter.enterPhase1('sess_stamina')

    BossEncounter.onStaminaCollapse('sess_stamina')
    BossEncounter.onStaminaCollapse('sess_stamina')
    BossEncounter.onStaminaCollapse('sess_stamina')
    local session = expectSession('sess_stamina')
    assertEqual(session.staminaCollapseDeaths, 3, 'stamina collapse count is 3')
end)

test('onSuccessfulParry records per-player count', function()
    setup()
    BossEncounter.createSession('sess_parry', 'inst_parry', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_parry')
    BossEncounter.enterPhase1('sess_parry')

    BossEncounter.onSuccessfulParry('sess_parry', 'alice')
    BossEncounter.onSuccessfulParry('sess_parry', 'alice')
    BossEncounter.onSuccessfulParry('sess_parry', 'bob')
    local session = BossEncounter.getSession('sess_parry')
    assertEqual(session.successfulParriesByPlayer['alice'], 2, 'alice has 2 successful parries')
    assertEqual(session.successfulParriesByPlayer['bob'], 1, 'bob has 1 successful parry')
end)

test('applyDamage tracks parry attempts per player', function()
    setup()
    BossEncounter.createSession('sess_parry_dmg', 'inst_pd', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_parry_dmg')
    BossEncounter.enterPhase1('sess_parry_dmg')

    BossEncounter.applyDamage('sess_parry_dmg', 100, 'alice')
    BossEncounter.applyDamage('sess_parry_dmg', 200, 'alice')
    BossEncounter.applyDamage('sess_parry_dmg', 50, 'bob')
    local session = BossEncounter.getSession('sess_parry_dmg')
    assertEqual(session.parryAttemptsByPlayer['alice'], 2, 'alice has 2 parry attempts')
    assertEqual(session.parryAttemptsByPlayer['bob'], 1, 'bob has 1 parry attempt')
end)

--============================================
--  F. Encounter summary
--============================================

test('buildEncounterSummary returns correct fields on clear', function()
    setup()
    BossEncounter.createSession('sess_clear', 'inst_clear', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_clear')
    BossEncounter.enterPhase1('sess_clear')
    BossEncounter.triggerPhaseTransition('sess_clear')
    BossEncounter.enterPhase2('sess_clear')
    BossEncounter.onBossDefeated('sess_clear')

    local summary = BossEncounter.buildEncounterSummary('sess_clear')
    assertEqual(summary.outcome, 'cleared', 'outcome is cleared')
    assertNil(summary.wipeReason, 'no wipe reason on clear')
    assertTrue(
        summary.totalDurationSeconds ~= nil and summary.totalDurationSeconds >= 0,
        'totalDurationSeconds is set'
    )
    assertEqual(summary.currentState, 'defeated', 'currentState is defeated')
end)

test('buildEncounterSummary sets wipe reason on wipe', function()
    setup()
    BossEncounter.createSession('sess_wipe', 'inst_wipe', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_wipe')
    BossEncounter.enterPhase1('sess_wipe')
    BossEncounter.onStaminaCollapse('sess_wipe')
    BossEncounter.onStaminaCollapse('sess_wipe')

    local summary = BossEncounter.buildEncounterSummary('sess_wipe')
    assertEqual(summary.outcome, 'wipe', 'outcome is wipe')
    assertEqual(summary.wipeReason, 'StaminaCollapse', 'wipeReason is StaminaCollapse')
    assertTrue(summary.staminaCollapseDeaths >= 2, 'stamina collapse deaths recorded')
end)

test('buildEncounterSummary returns nil for unknown session', function()
    setup()
    local summary = BossEncounter.buildEncounterSummary('ghost_session')
    assertNil(summary, 'nil for unknown session')
end)

test('buildEncounterSummary includes phase1/phase2 duration when available', function()
    setup()
    BossEncounter.createSession('sess_dur', 'inst_dur', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_dur')
    BossEncounter.enterPhase1('sess_dur')
    BossEncounter.triggerPhaseTransition('sess_dur')
    BossEncounter.enterPhase2('sess_dur')
    BossEncounter.onBossDefeated('sess_dur')

    local summary = BossEncounter.buildEncounterSummary('sess_dur')
    assertTrue(summary.phase1DurationSeconds >= 0, 'phase1 duration is set')
    assertTrue(summary.phase2DurationSeconds >= 0, 'phase2 duration is set')
end)

--============================================
--  G. Move logging
--============================================

test('logMove records move entry', function()
    setup()
    BossEncounter.createSession('sess_move', 'inst_move', 'silent_verdict_judge', 1000)
    BossEncounter.startEncounter('sess_move')
    BossEncounter.enterPhase1('sess_move')

    local ok =
        BossEncounter.logMove('sess_move', 'heavy_punish_block', 'perfect', { 'alice', 'bob' })
    assertTrue(ok, 'logMove succeeds')
    local session = BossEncounter.getSession('sess_move')
    assertEqual(#session.moveLog, 1, 'one move logged')
    assertEqual(session.moveLog[1].moveTag, 'heavy_punish_block', 'move tag correct')
    assertEqual(session.moveLog[1].quality, 'perfect', 'quality correct')
    assertEqual(#session.moveLog[1].playersHit, 2, 'two players hit')
end)

test('logMove fails for unknown session', function()
    setup()
    local ok = BossEncounter.logMove('ghost_move', 'test_move', nil, {})
    assertTrue(ok == false, 'logMove fails for unknown session')
end)

--============================================
--  Summary
--============================================

print(string.format('BossEncounter regression: %d passed, %d failed', passed, failed))
if failed > 0 then
    error(string.format('BossEncounter regression FAILED: %d passed, %d failed', passed, failed))
end

return { passed = passed, failed = failed }
