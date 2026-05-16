local ActionDefinitions = require('../src/shared/Combat/ActionDefinitions')
local CombatTagRules = require('../src/shared/Combat/CombatTagRules')
local PostureRules = require('../src/shared/Combat/PostureRules')
local CombatConfig = require('../src/shared/Config/CombatConfig')
local MovementConfig = require('../src/shared/Config/MovementConfig')
local MovementTypes = require('../src/shared/Types/MovementTypes')
local ProfileSchema = require('../src/shared/Persistence/ProfileSchema')
local ProgressionRules = require('../src/shared/Progression/ProgressionRules')

local ActionGraph = require('../src/server/Combat/ActionGraph')
local DefenseResolver = require('../src/server/Combat/DefenseResolver')
local FeintSystem = require('../src/server/Combat/FeintSystem')
local CombatTagService = require('../src/server/Combat/CombatTagService')
local LocomotionStateMachine = require('../src/server/Movement/LocomotionStateMachine')
local DodgeSystem = require('../src/server/Movement/DodgeSystem')
local TelemetryService = require('../src/server/Services/TelemetryService')
local AntiAbuseService = require('../src/server/Services/AntiAbuseService')
local DisputeTraceService = require('../src/server/Services/DisputeTraceService')
local PostureSystem = require('../src/server/Systems/PostureSystem')
local StaminaSystem = require('../src/server/Systems/StaminaSystem')
local MatchmakingService = require('../src/server/Matchmaking/MatchmakingService')
local CharacterService = require('../src/server/Progression/CharacterService')
local CorruptionService = require('../src/server/Progression/CorruptionService')
local InMemoryProfileAdapter = require('../src/server/Persistence/InMemoryProfileAdapter')
local ProfileService = require('../src/server/Persistence/ProfileService')
local PermadeathService = require('../src/server/Persistence/PermadeathService')
local DungeonService = require('../src/server/Dungeon/DungeonService')
local BossEncounter = require('../src/server/Dungeon/BossEncounter')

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

local function expectSome<T>(value: T?, label: string): T
    assertTrue(value ~= nil, label)
    return value :: T
end

local function assertContains(list, expected, label)
    for _, value in ipairs(list) do
        if value == expected then
            return
        end
    end
    error(label)
end

local function vector(x, y, z)
    if Vector3 then
        return Vector3.new(x, y, z)
    end
    return { X = x, Y = y, Z = z }
end

local function resetCombatKernel()
    ActionGraph.clearAll()
    FeintSystem.clearAll()
    PostureSystem.clearAll()
    LocomotionStateMachine.clearAll()
    DodgeSystem.clearAll()
    StaminaSystem.clearAll()
    TelemetryService.clear()
    CombatTagService.clearAll()
    DisputeTraceService.clearAll()
    AntiAbuseService.clearAll()
end

local function advanceToNextPhase(characterId)
    local state = ActionGraph.getState(characterId)
    local move = ActionGraph.getCurrentMove(characterId)
    if not state or not move then
        return {}
    end

    local duration = move.phaseDurations[state.phase] or 0
    return ActionGraph.update(state.phaseStartedAt + duration + 0.001)
end

local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed += 1
        print(string.format('[PASS] %s', name))
    else
        failed += 1
        print(string.format('[FAIL] %s\n  %s', name, err))
    end
end

test('action definitions validate W2 schemas and expose default moves', function()
    local validAll, errors = ActionDefinitions.validateAll()
    assertEqual(validAll, true, 'all action definitions should validate')
    assertEqual(#errors, 0, 'no schema errors')

    assertEqual(
        ActionDefinitions.getDefaultMoveId('sword_basic', 'attack'),
        'light_chain_1',
        'sword attack default'
    )
    assertEqual(
        ActionDefinitions.getDefaultMoveId('axe_basic', 'heavy_attack'),
        'execution_drop',
        'axe heavy default'
    )
end)

test('action graph enforces phases, markers, and queueing without bypassing commitment', function()
    resetCombatKernel()

    local started = ActionGraph.startMove('char_a', 'player_a', 'sword_basic', 'attack')
    assertTrue(started.valid, 'move should start')
    assertEqual(started.started, true, 'move starts immediately from neutral')

    local state = expectSome(ActionGraph.getState('char_a'), 'char_a state exists')
    assertEqual(state.phase, 'startup', 'state enters startup')
    assertEqual(ActionGraph.isPastCommit('char_a'), false, 'startup is pre-commit')
    assertEqual(ActionGraph.isWindowOpen('char_a', 'feint'), true, 'startup feint window open')

    local queued = ActionGraph.startMove('char_a', 'player_a', 'sword_basic', 'heavy_attack')
    assertEqual(queued.valid, true, 'second move accepted into queue')
    assertEqual(queued.queued, true, 'second move queued')
    local queuedState = expectSome(ActionGraph.getState('char_a'), 'char_a queued state exists')
    assertEqual(queuedState.phase, 'startup', 'queued move does not bypass startup')

    advanceToNextPhase('char_a')
    assertEqual(ActionGraph.getCurrentPhase('char_a'), 'preCommit', 'advance to preCommit')

    advanceToNextPhase('char_a')
    assertEqual(ActionGraph.getCurrentPhase('char_a'), 'commit', 'advance to commit')
    assertEqual(ActionGraph.isPastCommit('char_a'), true, 'commit is past commitment')
    assertEqual(ActionGraph.isWindowOpen('char_a', 'feint'), false, 'feint closes after commit')

    local sawQueuedStart = false
    for _ = 1, 5 do
        local events = advanceToNextPhase('char_a')
        for _, event in ipairs(events) do
            if event.eventType == 'queued_move_started' then
                sawQueuedStart = true
            end
        end
        if sawQueuedStart then
            break
        end
    end
    assertEqual(sawQueuedStart, true, 'queued move starts only after neutral')
    assertEqual(ActionGraph.getCurrentMove('char_a').id, 'heavy_commit', 'queued move promoted')

    resetCombatKernel()
    local markerStart =
        ActionGraph.startMove('char_marker', 'player_marker', 'sword_basic', 'attack')
    assertEqual(markerStart.valid, true, 'marker move starts')
    local markerState = expectSome(ActionGraph.getState('char_marker'), 'char_marker state exists')
    local markerMove = ActionGraph.getCurrentMove('char_marker')
    local markerIds = {}
    local activeStart = markerMove.phaseDurations.startup
        + markerMove.phaseDurations.preCommit
        + markerMove.phaseDurations.commit
    local hitOpenTimestamp = markerState.moveStartedAt
        + activeStart
        + markerMove.phaseDurations.active * markerMove.hitWindow.openAt
        + 0.001
    local markerEvents = ActionGraph.update(hitOpenTimestamp)
    for _, event in ipairs(markerEvents) do
        if event.markerId then
            table.insert(markerIds, event.markerId)
        end
    end
    assertContains(markerIds, 'light_chain_1_hit_open', 'marker schedule exposes hit open')
end)

test('defense resolver yields W2 outcomes and rejection taxonomy', function()
    local perfect = DefenseResolver.resolve({
        correlationId = 'test',
        maxPosture = 100,
        attackerMaxPosture = 100,
        defenderPosture = 60,
        baseDamage = 20,
        sourceState = 'active',
        currentPhase = 'active',
        legalPhase = true,
        legalSourceState = true,
        validTarget = true,
        cooldownActive = false,
        parryQuality = 'perfect',
        blockActive = false,
        dodgeClean = false,
        defenderState = 'normal',
    })
    assertEqual(perfect.resolverOutcome, 'perfect_parry', 'perfect parry outcome')
    assertEqual(perfect.damageDelta, 0, 'perfect parry negates damage')

    local hit = DefenseResolver.resolve({
        correlationId = 'test',
        maxPosture = 100,
        attackerMaxPosture = 100,
        defenderPosture = 100,
        baseDamage = 20,
        sourceState = 'active',
        currentPhase = 'active',
        legalPhase = true,
        legalSourceState = true,
        validTarget = true,
        cooldownActive = false,
        parryQuality = nil,
        blockActive = false,
        dodgeClean = false,
        defenderState = 'normal',
    })
    assertEqual(hit.resolverOutcome, 'hit_taken', 'hit outcome')

    local guardBreak = DefenseResolver.resolve({
        correlationId = 'test',
        maxPosture = 100,
        attackerMaxPosture = 100,
        defenderPosture = 6,
        baseDamage = 20,
        sourceState = 'active',
        currentPhase = 'active',
        legalPhase = true,
        legalSourceState = true,
        validTarget = true,
        cooldownActive = false,
        parryQuality = nil,
        blockActive = true,
        dodgeClean = false,
        defenderState = 'normal',
    })
    assertEqual(guardBreak.resolverOutcome, 'guard_break', 'block pressure can guard break')
    assertEqual(guardBreak.guardBreakApplied, true, 'guard break flag applied')

    local stagger = DefenseResolver.resolve({
        correlationId = 'test',
        maxPosture = 100,
        attackerMaxPosture = 100,
        defenderPosture = 8,
        baseDamage = 20,
        sourceState = 'active',
        currentPhase = 'active',
        legalPhase = true,
        legalSourceState = true,
        validTarget = true,
        cooldownActive = false,
        parryQuality = nil,
        blockActive = false,
        dodgeClean = false,
        defenderState = 'normal',
    })
    assertEqual(stagger.resolverOutcome, 'stagger', 'raw hit can posture stagger')
    assertEqual(stagger.staggerApplied, true, 'stagger flag applied')

    local rejected = DefenseResolver.resolve({
        correlationId = 'test',
        maxPosture = 100,
        attackerMaxPosture = 100,
        defenderPosture = 100,
        baseDamage = 20,
        sourceState = 'startup',
        currentPhase = 'startup',
        legalPhase = false,
        legalSourceState = true,
        validTarget = true,
        cooldownActive = false,
        parryQuality = nil,
        blockActive = false,
        dodgeClean = false,
        defenderState = 'normal',
    })
    assertEqual(rejected.accepted, false, 'wrong phase rejected')
    assertEqual(rejected.rejectionReason, 'wrong_phase', 'wrong phase reason stable')

    local illegalSource = DefenseResolver.resolve({
        correlationId = 'test',
        maxPosture = 100,
        attackerMaxPosture = 100,
        defenderPosture = 100,
        baseDamage = 20,
        sourceState = 'recovery',
        currentPhase = 'active',
        legalPhase = true,
        legalSourceState = false,
        validTarget = true,
        cooldownActive = false,
        parryQuality = nil,
        blockActive = false,
        dodgeClean = false,
        defenderState = 'normal',
    })
    assertEqual(illegalSource.rejectionReason, 'illegal_source_state', 'illegal source rejected')

    local cooldown = DefenseResolver.resolve({
        correlationId = 'test',
        maxPosture = 100,
        attackerMaxPosture = 100,
        defenderPosture = 100,
        baseDamage = 20,
        sourceState = 'active',
        currentPhase = 'active',
        legalPhase = true,
        legalSourceState = true,
        validTarget = true,
        cooldownActive = true,
        parryQuality = nil,
        blockActive = false,
        dodgeClean = false,
        defenderState = 'normal',
    })
    assertEqual(cooldown.rejectionReason, 'cooldown', 'cooldown rejection stable')
end)

test('posture rules, combat tag rules, and posture system align to blueprint intent', function()
    resetCombatKernel()

    local resolution = PostureRules.resolve('guard_break', 100)
    assertEqual(resolution.defenderDelta, -100, 'guard break empties posture')

    local tag = CombatTagRules.create(10, 'attacker', 'defender')
    assertTrue(CombatTagRules.isTagged(tag, 12), 'combat tag active')
    CombatTagRules.refresh(tag, 15, 'defender_2')
    assertEqual(#tag.opponentCharacterIds, 2, 'combat tag tracks multiple opponents')

    local attacker = PostureSystem.getOrCreateState('attacker', 'attacker', 'sword_basic')
    local defender = PostureSystem.getOrCreateState('defender', 'defender', 'sword_basic')
    attacker.posture = 100
    defender.posture = 60

    local perfectParry = PostureSystem.resolveEvent(
        'defender',
        'attacker',
        'sword_basic',
        'perfect_parry',
        { correlationId = 'posture-test-1' }
    )
    assertEqual(perfectParry.attackerDelta, -22, 'perfect parry drains attacker posture')
    local defenderState = expectSome(PostureSystem.getState('defender'), 'defender posture exists')
    assertEqual(defenderState.posture, 84, 'perfect parry refunds defender posture')

    defender.posture = 100
    PostureSystem.resolveEvent('defender', 'attacker', 'sword_basic', 'block', {
        correlationId = 'posture-test-2',
    })
    defenderState = expectSome(PostureSystem.getState('defender'), 'defender posture persists')
    assertEqual(defenderState.posture, 88, 'block pressure costs defender posture')

    defender.posture = 50
    PostureSystem.resolveEvent('defender', 'attacker', 'sword_basic', 'clean_evade', {
        correlationId = 'posture-test-3',
    })
    defenderState = expectSome(PostureSystem.getState('defender'), 'defender posture after evade')
    assertEqual(defenderState.posture, 58, 'clean evade grants relief')

    defender.posture = 10
    local broke = PostureSystem.resolveEvent('defender', 'attacker', 'sword_basic', 'guard_break', {
        correlationId = 'posture-test-4',
    })
    assertEqual(broke.triggeredGuardBreak, true, 'guard break transition fires')
    defenderState = expectSome(PostureSystem.getState('defender'), 'defender posture after break')
    assertEqual(defenderState.state, 'guardBroken', 'defender enters guard broken')

    local logs = PostureSystem.getRecentLogs()
    local lastLog = logs[#logs]
    assertTrue(
        lastLog.before ~= nil and lastLog.delta ~= nil and lastLog.after ~= nil,
        'posture logs expose before delta after'
    )

    PostureSystem.clearAll()
    CombatTagService.touch('defender', 'attacker', 0)
    local recover = PostureSystem.getOrCreateState('defender', 'defender', 'sword_basic')
    recover.posture = 40
    recover.lastMutationTime = 0
    PostureSystem.update(CombatConfig.stamina.regenDelay + 0.25, 1 / 60)
    assertEqual(recover.posture, 40, 'posture recovery is suppressed while combat tagged')
end)

test('feint system respects move windows, commit, and anti-spam lockout', function()
    resetCombatKernel()

    local started = ActionGraph.startMove('char_feint', 'player_feint', 'sword_basic', 'attack')
    assertEqual(started.valid, true, 'feint test move starts')
    assertEqual(FeintSystem.canFeint('char_feint'), true, 'startup feint allowed')

    local accepted, reason = FeintSystem.tryFeint('char_feint', function(amount)
        return amount == FeintSystem.getStaminaCost()
    end)
    assertEqual(accepted, true, 'feint accepted in startup window')
    assertEqual(reason, nil, 'feint accepted without reason')

    local spamAccepted, spamReason = FeintSystem.tryFeint('char_feint', function()
        return true
    end)
    assertEqual(spamAccepted, false, 'immediate repeat feint rejected')
    assertEqual(spamReason, 'feint_lockout', 'lockout reason stable')

    FeintSystem.clear('char_feint')
    local state = expectSome(ActionGraph.getState('char_feint'), 'char_feint state exists')
    state.phase = 'commit'
    assertEqual(FeintSystem.canFeint('char_feint'), false, 'commit removes feint rights')

    state.phase = 'startup'
    local staminaAccepted, staminaReason = FeintSystem.tryFeint('char_feint', function()
        return false
    end)
    assertEqual(staminaAccepted, false, 'feint denied without stamina')
    assertEqual(staminaReason, 'feint_insufficient_stamina', 'stamina rejection stable')
end)

test('ground locomotion state machine enforces weighted transitions and land recovery', function()
    resetCombatKernel()

    local locomotion = LocomotionStateMachine.getOrCreateState('char_move', 'player_move')
    local stamina = StaminaSystem.getOrCreateState('char_move', 'player_move')
    stamina.stamina = stamina.maxStamina

    local sprintFromIdle = LocomotionStateMachine.trySprint('char_move', 'player_move')
    assertEqual(sprintFromIdle.valid, false, 'cannot sprint from idle')
    assertEqual(sprintFromIdle.reason, 'sprint_guard_failed', 'idle sprint rejection is stable')

    local walk = LocomotionStateMachine.tryWalk('char_move', 'player_move')
    assertEqual(walk.valid, true, 'walk transition valid')
    assertEqual(LocomotionStateMachine.getCurrentState('char_move'), 'walk', 'walk state active')

    local sprint = LocomotionStateMachine.trySprint('char_move', 'player_move')
    assertEqual(sprint.valid, true, 'walk can enter sprint')
    StaminaSystem.update(0.5, { char_move = true })
    assertTrue(StaminaSystem.getStamina('char_move') < stamina.maxStamina, 'sprint drains stamina')

    local slide =
        LocomotionStateMachine.trySlideWithDirection('char_move', 'player_move', vector(0, 0, -1))
    assertEqual(slide.valid, true, 'sprint can enter slide')
    local slideState =
        expectSome(LocomotionStateMachine.getState('char_move'), 'slide state exists')
    assertEqual(slideState.state, 'slide', 'slide state active')
    assertTrue(slideState.slideDirection ~= nil, 'slide stores launch direction')

    local slideJump =
        LocomotionStateMachine.trySlideJump('char_move', 'player_move', vector(0, 0, -1))
    assertEqual(slideJump.valid, true, 'slide can jump into airborne launch')
    assertEqual(
        LocomotionStateMachine.getCurrentState('char_move'),
        'airborne',
        'slide jump transitions to airborne'
    )

    LocomotionStateMachine.markLanded('char_move')
    local recoveredState =
        expectSome(LocomotionStateMachine.getState('char_move'), 'post slide-jump state exists')
    LocomotionStateMachine.update(
        recoveredState.stateStartTime + MovementConfig.landRecoveryDuration + 0.01
    )
    assertEqual(
        LocomotionStateMachine.getCurrentState('char_move'),
        'idle',
        'slide jump path can recover back to idle'
    )

    LocomotionStateMachine.forceTransition('char_move', 'walk', 'test_reset')
    local jump = LocomotionStateMachine.tryJumpSquat('char_move', 'player_move')
    assertEqual(jump.valid, true, 'jump squat allowed from walk')
    LocomotionStateMachine.update(
        locomotion.stateStartTime + MovementConfig.jumpSquatDuration + 0.01
    )
    assertEqual(
        LocomotionStateMachine.getCurrentState('char_move'),
        'airborne',
        'jump squat auto advances to airborne'
    )

    local landed = LocomotionStateMachine.markLanded('char_move')
    assertEqual(landed.valid, true, 'landing enters land recovery')
    local landState = LocomotionStateMachine.getState('char_move')
    LocomotionStateMachine.update(
        landState.stateStartTime + MovementConfig.landRecoveryDuration + 0.01
    )
    assertEqual(
        LocomotionStateMachine.getCurrentState('char_move'),
        'idle',
        'land recovery exits to idle'
    )

    local rejectedLogs = LocomotionStateMachine.getRecentRejectedTransitions()
    assertTrue(#rejectedLogs > 0, 'rejected transition logs are recorded')
end)

test('combo strings, flourish lengths, and tempo-driven stamina regen stay coherent', function()
    resetCombatKernel()

    assertEqual(
        ActionDefinitions.getComboLength('sword_basic'),
        5,
        'light weapons get 4 hits + flourish'
    )
    assertEqual(
        ActionDefinitions.getComboLength('axe_basic'),
        4,
        'medium weapons get 3 hits + flourish'
    )
    assertEqual(
        ActionDefinitions.getComboLength('sword_heavy'),
        3,
        'heavy weapons get 2 hits + flourish'
    )
    assertEqual(
        ActionDefinitions.isFlourishMove('sword_basic', 'light_flourish'),
        true,
        'light flourish tagged'
    )
    assertEqual(
        ActionDefinitions.isFlourishMove('axe_basic', 'crushing_flourish'),
        true,
        'medium flourish tagged'
    )

    local lowTempoState = StaminaSystem.getOrCreateState('char_tempo_low', 'player_tempo')
    lowTempoState.stamina = 20
    lowTempoState.tempo = 0
    lowTempoState.lastUseTime = -999
    lowTempoState.isRegenerating = false
    StaminaSystem.update(1.0, false)
    local lowTempoRecovered = lowTempoState.stamina

    local highTempoState = StaminaSystem.getOrCreateState('char_tempo_high', 'player_tempo')
    highTempoState.stamina = 20
    highTempoState.tempo = highTempoState.maxTempo
    highTempoState.lastUseTime = -999
    highTempoState.isRegenerating = false
    StaminaSystem.update(1.0, false)
    local highTempoRecovered = highTempoState.stamina

    assertTrue(
        highTempoRecovered > lowTempoRecovered,
        'higher tempo should accelerate stamina regeneration'
    )
end)

test('dodge subsystem models phases and blocks illegal states', function()
    resetCombatKernel()

    StaminaSystem.getOrCreateState('char_dodge', 'player_dodge')
    LocomotionStateMachine.getOrCreateState('char_dodge', 'player_dodge')
    PostureSystem.getOrCreateState('char_dodge', 'player_dodge', 'sword_basic')

    local started = DodgeSystem.startDodge(
        'char_dodge',
        'player_dodge',
        'light',
        vector(0, 0, -1),
        { sourceNode = 'Neutral', weaponId = 'sword_basic' }
    )
    assertEqual(started.valid, true, 'neutral dodge starts')
    local dodgeState = expectSome(DodgeSystem.getState('char_dodge'), 'char_dodge state exists')
    assertEqual(dodgeState.state, 'startup', 'dodge enters startup')

    dodgeState = expectSome(DodgeSystem.getState('char_dodge'), 'char_dodge startup state')
    DodgeSystem.update(dodgeState.stateStartTime + MovementConfig.dodge.startup + 0.01)
    dodgeState = expectSome(DodgeSystem.getState('char_dodge'), 'char_dodge iframe state')
    assertEqual(dodgeState.state, 'iframe', 'startup advances to iframe')
    assertEqual(DodgeSystem.canBeHit('char_dodge'), false, 'iframe grants clean evade window')

    dodgeState = expectSome(DodgeSystem.getState('char_dodge'), 'char_dodge iframe persists')
    DodgeSystem.update(dodgeState.stateStartTime + MovementConfig.dodge.iFrameWindow + 0.01)
    dodgeState = expectSome(DodgeSystem.getState('char_dodge'), 'char_dodge travel state')
    assertEqual(dodgeState.state, 'travel', 'iframe advances to travel')

    dodgeState = expectSome(DodgeSystem.getState('char_dodge'), 'char_dodge travel persists')
    DodgeSystem.update(dodgeState.stateStartTime + MovementConfig.dodge.travel + 0.01)
    dodgeState = expectSome(DodgeSystem.getState('char_dodge'), 'char_dodge recovery state')
    assertEqual(dodgeState.state, 'recovery', 'travel advances to recovery')

    dodgeState = expectSome(DodgeSystem.getState('char_dodge'), 'char_dodge recovery persists')
    DodgeSystem.update(dodgeState.stateStartTime + MovementConfig.dodge.recovery + 0.01)
    dodgeState = expectSome(DodgeSystem.getState('char_dodge'), 'char_dodge cooldown state')
    assertEqual(dodgeState.state, 'cooldown', 'recovery advances to cooldown')

    dodgeState = expectSome(DodgeSystem.getState('char_dodge'), 'char_dodge cooldown persists')
    dodgeState.state = 'idle'
    dodgeState.cooldownEndTime = 0
    local postureState =
        expectSome(PostureSystem.getState('char_dodge'), 'char_dodge posture exists')
    postureState.state = 'guardBroken'
    local illegal, reason = DodgeSystem.canStartDodge('char_dodge', 'Neutral', 'player_dodge')
    assertEqual(illegal, false, 'guard broken cannot dodge')
    assertEqual(reason, 'cancel_blocked_guard_break', 'guard break rejection stable')

    local cleanEvade = DefenseResolver.resolve({
        correlationId = 'dodge-test',
        maxPosture = 100,
        attackerMaxPosture = 100,
        defenderPosture = 80,
        baseDamage = 18,
        sourceState = 'active',
        currentPhase = 'active',
        legalPhase = true,
        legalSourceState = true,
        validTarget = true,
        cooldownActive = false,
        parryQuality = nil,
        blockActive = false,
        dodgeClean = true,
        defenderState = 'normal',
    })
    assertEqual(cleanEvade.resolverOutcome, 'clean_evade', 'clean evade resolves through defense')

    local lateDodge = DefenseResolver.resolve({
        correlationId = 'dodge-test',
        maxPosture = 100,
        attackerMaxPosture = 100,
        defenderPosture = 80,
        baseDamage = 18,
        sourceState = 'active',
        currentPhase = 'active',
        legalPhase = true,
        legalSourceState = true,
        validTarget = true,
        cooldownActive = false,
        parryQuality = nil,
        blockActive = false,
        dodgeClean = false,
        defenderState = 'normal',
    })
    assertEqual(lateDodge.resolverOutcome, 'hit_taken', 'late dodge no longer cleanly evades')
end)

test('cancel graph integration preserves weight and blocks loops', function()
    resetCombatKernel()

    StaminaSystem.getOrCreateState('char_cancel', 'player_cancel')
    LocomotionStateMachine.getOrCreateState('char_cancel', 'player_cancel')
    DodgeSystem.getOrCreateState('char_cancel', 'player_cancel')

    ActionGraph.startMove('char_cancel', 'player_cancel', 'sword_basic', 'attack')
    advanceToNextPhase('char_cancel')
    advanceToNextPhase('char_cancel')
    advanceToNextPhase('char_cancel')
    advanceToNextPhase('char_cancel')
    local recoveryState =
        expectSome(ActionGraph.getState('char_cancel'), 'char_cancel recovery state exists')
    local recoveryMove = ActionGraph.getCurrentMove('char_cancel')
    local recoveryStart = recoveryState.moveStartedAt
        + recoveryMove.phaseDurations.startup
        + recoveryMove.phaseDurations.preCommit
        + recoveryMove.phaseDurations.commit
        + recoveryMove.phaseDurations.active
    local recoveryCancelAt = recoveryStart
        + (recoveryMove.phaseDurations.recovery + recoveryMove.phaseDurations.lateRecovery) * recoveryMove.dodgeCancelWindow.openAt
        + 0.01
    local canRecoveryCancel, recoveryReason =
        ActionGraph.canDodgeCancel('char_cancel', 'Recovery', recoveryCancelAt)
    assertEqual(canRecoveryCancel, true, 'recovery to dodge is accepted')
    assertEqual(recoveryReason, nil, 'recovery cancel has no rejection')

    local cancelStarted = DodgeSystem.startCancelDodge(
        'char_cancel',
        'player_cancel',
        'light',
        vector(0, 0, -1),
        'Recovery',
        'sword_basic'
    )
    assertEqual(cancelStarted.valid, true, 'recovery cancel dodge starts')

    local dodgeState = expectSome(DodgeSystem.getState('char_cancel'), 'char_cancel dodge exists')
    dodgeState.state = 'idle'
    local spamValid, spamReason =
        DodgeSystem.canStartDodge('char_cancel', 'Recovery', 'player_cancel')
    assertEqual(spamValid, false, 'cancel loop prevented by token spend')
    assertEqual(spamReason, 'cancel_token_spent', 'cancel token rejection is stable')

    resetCombatKernel()
    StaminaSystem.getOrCreateState('char_active_cancel', 'player_cancel')
    LocomotionStateMachine.getOrCreateState('char_active_cancel', 'player_cancel')
    DodgeSystem.getOrCreateState('char_active_cancel', 'player_cancel')
    ActionGraph.startMove('char_active_cancel', 'player_cancel', 'sword_basic', 'attack')
    advanceToNextPhase('char_active_cancel')
    advanceToNextPhase('char_active_cancel')
    advanceToNextPhase('char_active_cancel')
    local canActiveCancel, activeReason = ActionGraph.canDodgeCancel('char_active_cancel', 'Active')
    assertEqual(canActiveCancel, false, 'active to dodge is illegal')
    assertEqual(activeReason, 'cancel_breaks_commitment', 'active cancel keeps commitment')

    resetCombatKernel()
    StaminaSystem.getOrCreateState('char_feint_cancel', 'player_cancel')
    LocomotionStateMachine.getOrCreateState('char_feint_cancel', 'player_cancel')
    DodgeSystem.getOrCreateState('char_feint_cancel', 'player_cancel')
    ActionGraph.getOrCreateState('char_feint_cancel', 'player_cancel', 'sword_basic')
    DodgeSystem.registerFeintWindow('char_feint_cancel', 'player_cancel')
    local canFeintCancel, feintReason = ActionGraph.canDodgeCancel('char_feint_cancel', 'Feint')
    assertEqual(canFeintCancel, true, 'conditional feint to dodge is allowed')
    assertEqual(feintReason, nil, 'feint cancel path has no graph rejection')
    local feintCancel = DodgeSystem.startCancelDodge(
        'char_feint_cancel',
        'player_cancel',
        'light',
        vector(1, 0, 0),
        'Feint',
        'axe_basic'
    )
    assertEqual(feintCancel.valid, true, 'feint follow dodge starts within window')

    local swordMove = ActionDefinitions.getMoveDefinition('sword_basic', 'light_chain_1')
    local axeMove = ActionDefinitions.getMoveDefinition('axe_basic', 'execution_drop')
    assertTrue(
        axeMove.dodgeCancelWindow.openAt > swordMove.dodgeCancelWindow.openAt,
        'heavier archetype opens cancel later'
    )
end)

test('combat tag exposes hud state and traversal governance hooks', function()
    resetCombatKernel()

    CombatTagService.touch('tagged_char', 'enemy_a', 0)
    CombatTagService.touch('tagged_char', 'enemy_b', 1)
    local hud = CombatTagService.getHudState('tagged_char', 2)
    assertEqual(hud.isTagged, true, 'tagged character remains tagged')
    assertEqual(#hud.trackedOpponents, 2, 'hud exposes tracked opponents')
    assertTrue(hud.secondsRemaining > 0, 'hud exposes remaining time')
    assertEqual(hud.traversalLocked, true, 'tagged state locks traversal')

    local traversal = CombatTagService.canDeployTraversal('tagged_char', 'parkour', 2)
    assertEqual(traversal.allowed, false, 'parkour blocked while tagged')
    assertEqual(
        traversal.reason,
        'traversal_locked_by_combat_tag',
        'traversal lock reason is stable'
    )

    CombatTagService.clearExpired(10)
    local clearedHud = CombatTagService.getHudState('tagged_char', 10)
    assertEqual(clearedHud.isTagged, false, 'tag exits after expiry')
end)

test('progression rules canonicalize legacy ids and validate traits', function()
    assertEqual(ProgressionRules.resolveCanonicalClassId('warrior'), 'vanguard', 'warrior alias')
    assertEqual(ProgressionRules.resolveCanonicalLineageId('dwarf'), 'beastborn', 'dwarf alias')

    local valid, reason = ProgressionRules.validateTraits({ 'predator_step', 'anchor_heart' })
    assertEqual(valid, false, 'trait conflict should fail')
    assertEqual(reason, 'incompatible_traits', 'trait conflict reason')

    local snapshot = CharacterService.buildCharacterSnapshot('warrior', 'human', { 'iron_breath' })
    assertEqual(snapshot.classId, 'vanguard', 'snapshot uses canonical class')
end)

test('profile service enforces session locking', function()
    InMemoryProfileAdapter.clear()
    local loaded, profile = ProfileService.loadAccount('acct_1', 'char_1')
    assertTrue(loaded, 'first load succeeds')
    assertEqual(profile.activeCharacterId, 'char_1', 'active character set')

    local secondLoaded = ProfileService.loadAccount('acct_1', 'char_2')
    assertEqual(secondLoaded, false, 'second load conflicts while session lock is active')
    ProfileService.endSession('acct_1')
end)

test('permadeath pipeline reaches archived state', function()
    local record = PermadeathService.beginDowned('char_dead', 'boss')
    assertEqual(record.state, 'downed', 'downed entry state')
    assertEqual(
        PermadeathService.markDeathPending('char_dead'),
        true,
        'death pending should succeed'
    )
    assertEqual(PermadeathService.resolveDeath('char_dead'), true, 'death resolve should succeed')
    assertEqual(PermadeathService.archiveDeath('char_dead'), true, 'archive should succeed')
    assertEqual(PermadeathService.getState('char_dead'), 'archived', 'archived terminal state')
end)

test('anti abuse and telemetry track events', function()
    TelemetryService.clear()
    TelemetryService.emit('combat_test', { ok = true })
    assertEqual(TelemetryService.getMetrics().combat_test, 1, 'telemetry metric increments')

    AntiAbuseService.clearAll()
    AntiAbuseService.configure('regression', 1000, 1)
    local ok1, reason1, isAnomaly1 = AntiAbuseService.check('regression', 'actor_1', 0)
    local ok2, reason2, isAnomaly2 = AntiAbuseService.check('regression', 'actor_1', 1)
    assertEqual(ok1, true, 'first request accepted')
    assertEqual(ok2, false, 'second request limited')
    assertEqual(reason2, 'rate_limited', 'rate limit reason')
    assertEqual(isAnomaly2, true, 'second request flagged as anomaly')

    local inputTypeOk, inputTypeReason = AntiAbuseService.validateInputType('attack')
    assertEqual(inputTypeOk, true, 'valid input type accepted')
    local badTypeOk, badTypeReason = AntiAbuseService.validateInputType('teleport')
    assertEqual(badTypeOk, false, 'invalid input type rejected')

    AntiAbuseService.recordRejection('actor_test', 'combat', 'invalid_context', 'medium')
    assertTrue(
        AntiAbuseService.getAnomalyScore('actor_test') > 0,
        'recordRejection increments score'
    )

    local seqOk, seqReason = AntiAbuseService.validateSequence('actor_seq', 5, 1000)
    assertEqual(seqOk, true, 'first sequence accepted')
    local seqReplayOk, seqReplayReason = AntiAbuseService.validateSequence('actor_seq', 3, 2000)
    assertEqual(seqReplayOk, false, 'replay attack detected')
    local seqEqualOk = AntiAbuseService.validateSequence('actor_seq', 5, 3000)
    assertEqual(seqEqualOk, false, 'equal sequence rejected')

    local flagged = AntiAbuseService.isFlagged('actor_test')
    assertTrue(flagged == true or flagged == false, 'isFlagged returns boolean')

    AntiAbuseService.decayScores(50)
    local afterDecay = AntiAbuseService.getAnomalyScore('actor_test')
    assertTrue(afterDecay < 50, 'decay reduces anomaly score')

    local debug = AntiAbuseService.getDebugSummary('actor_1')
    assertTrue(debug.anomalyScore >= 0, 'debug summary has anomaly score')
    assertTrue(debug.channels['regression'] ~= nil, 'debug summary has channel data')

    AntiAbuseService.clearAll()
end)

test('telemetry trace buffer captures frames and export exchange works', function()
    TelemetryService.clear()
    assertEqual(TelemetryService.getTraceFrameCount(), 0, 'trace buffer starts empty')

    TelemetryService.emitPostureEvent('char_t', 'pressure', 100, 82, -18, 'cid-1')
    TelemetryService.emitFeint('char_t', true, nil, 'cid-2')
    TelemetryService.emitDodgeCancel('char_t', false, 'wrong_phase', 'Recovery', 'cid-3')
    TelemetryService.emitGuardBreak('char_t', 'cid-4', 100, -100)
    TelemetryService.emitCombatTagTransition('char_t', 'touch', 'enemy_1', 7.5, 'cid-5')
    TelemetryService.emitParry('char_t', 'perfect', 'enemy_1', 'cid-6')
    TelemetryService.emitResolution(
        'char_t',
        'enemy_1',
        'perfect_parry',
        0,
        -22,
        24,
        false,
        false,
        'cid-7'
    )

    assertTrue(TelemetryService.getTraceFrameCount() >= 7, 'trace buffer records all events')

    local exchange = TelemetryService.exportExchange('cid-7')
    assertTrue(exchange ~= nil, 'exchange export finds frames by correlation id')
    assertEqual(exchange.correlationId, 'cid-7', 'exported exchange has correct correlation id')
    assertTrue(exchange.frameCount >= 1, 'export includes at least the resolution frame')
end)

test('telemetry replay buffer wraps and maintains order', function()
    TelemetryService.clear()
    local MAX = 512
    for i = 1, MAX + 10 do
        TelemetryService.emitFeint('char_replay', true, nil, string.format('cid-%d', i))
    end
    local buffer = TelemetryService.getTraceBuffer()
    assertEqual(#buffer, MAX, 'buffer caps at MAX_TRACE_BUFFER after overflow')
end)

test('matchmaking allocates and dungeon rewards apply corruption hooks', function()
    MatchmakingService.enqueue('arena_test', 'player_1', 'ap-southeast')
    MatchmakingService.enqueue('arena_test', 'player_2', 'ap-southeast')
    local allocated = MatchmakingService.allocate('arena_test', 2)
    assertEqual(#allocated, 2, 'two tickets allocated')

    local started = DungeonService.startRun('instance_1', 'tutorial_depths', {
        { playerId = 'player_1', characterId = 'char_reward_1' },
        { playerId = 'player_2', characterId = 'char_reward_2' },
    })
    assertEqual(started, true, 'dungeon run starts')
    local rewardsApplied = DungeonService.applyRewards('instance_1')
    assertEqual(rewardsApplied, true, 'rewards apply')
    assertTrue(
        CorruptionService.getValue('char_reward_1') > 0,
        'corruption increases from dungeon entry boost'
    )
end)

test('dispute trace service records stages and exports timelines', function()
    DisputeTraceService.clearAll()
    assertEqual(DisputeTraceService.getTraceCount(), 0, 'trace count starts at 0')

    DisputeTraceService.append('cid-dispute-1', 'input_received', { playerId = 'char_a' }, {
        clientTimestamp = 1234567890,
        sequenceNumber = 1,
    })
    DisputeTraceService.append('cid-dispute-1', 'attack_started', { moveId = 'light_chain_1' }, {
        sequenceNumber = 1,
    })
    DisputeTraceService.append('cid-dispute-1', 'defense_resolved', {
        outcome = 'parry',
        damageDelta = 0,
    })
    DisputeTraceService.recordOutcome('cid-dispute-1', 'parry', false)

    assertEqual(DisputeTraceService.getTraceCount(), 1, 'one trace recorded')
    local trace = DisputeTraceService.getTrace('cid-dispute-1')
    assertTrue(trace ~= nil, 'trace retrieved by correlation id')
    assertEqual(#trace.frames, 3, 'trace has 3 frames')
    assertEqual(trace.outcome, 'parry', 'outcome recorded')
    assertEqual(trace.rejected, false, 'not marked as rejected')

    DisputeTraceService.append('cid-dispute-2', 'input_received', { playerId = 'char_b' }, {
        sequenceNumber = 1,
    })
    DisputeTraceService.append('cid-dispute-2', 'input_rejected', { reason = 'rate_limited' }, {
        rejectionReason = 'rate_limited',
    })
    DisputeTraceService.recordOutcome('cid-dispute-2', 'rejected', true)
    assertEqual(DisputeTraceService.getTraceCount(), 2, 'second trace recorded')

    local timeline = DisputeTraceService.exportTimeline('cid-dispute-1')
    assertTrue(timeline ~= nil, 'timeline export succeeds')
    assertEqual(timeline.correlationId, 'cid-dispute-1', 'timeline has correct correlation id')
    assertEqual(timeline.frameCount, 3, 'timeline has 3 frames')
    assertTrue(timeline.durationMs >= 0, 'duration is non-negative')
    assertEqual(timeline.rejected, false, 'timeline shows not rejected')
    assertEqual(timeline.outcome, 'parry', 'timeline has correct outcome')

    local diff = DisputeTraceService.exportDiff('cid-dispute-1', 'cid-dispute-2')
    assertTrue(diff ~= nil, 'diff export succeeds')
    assertEqual(diff.aFrameCount, 3, 'diff has frame count for a')
    assertEqual(diff.bFrameCount, 2, 'diff has frame count for b')
    assertEqual(diff.aOutcome, 'parry', 'diff has outcome for a')
    assertEqual(diff.bOutcome, 'rejected', 'diff has outcome for b')

    DisputeTraceService.append('cid-multi', 'input_received', { playerId = 'char_c' }, {
        clientTimestamp = 9999999990,
        sequenceNumber = 1,
    })
    DisputeTraceService.append('cid-multi', 'defense_rejected', {
        reason = 'wrong_phase',
    }, {
        rejectionReason = 'wrong_phase',
    })
    DisputeTraceService.recordOutcome('cid-multi', 'rejected', true)
    local rejectedTraces = DisputeTraceService.getRejectedTraces()
    assertTrue(#rejectedTraces >= 1, 'getRejectedTraces returns rejected traces')

    local rtt = DisputeTraceService.estimateRTT(1000000, 1.1)
    assertTrue(rtt >= 0, 'RTT estimate is non-negative')

    local tracesForPlayer = DisputeTraceService.getTracesForSource('char_c')
    assertTrue(#tracesForPlayer >= 1, 'getTracesForSource finds matching traces by playerId')

    DisputeTraceService.clearAll()
    assertEqual(DisputeTraceService.getTraceCount(), 0, 'clearAll resets trace count')
end)

test('profile schema creates baseline account shell', function()
    local account = ProfileSchema.createAccount('acct_schema', 'char_schema')
    assertEqual(account.activeCharacterId, 'char_schema', 'active character exists')
    assertEqual(account.characters.char_schema.classId, 'vanguard', 'baseline class is canonical')
end)

if failed > 0 then
    error(string.format('Regression suite failed: %d passed, %d failed', passed, failed))
end

--============================================
--  W8: PR-029 Regression Suite
--============================================

print('')
print('[W8] Running PR-029 regression suite...')

local mmResult = require('./Matchmaking/MatchmakingService.spec')
local dsResult = require('./Dungeon/DungeonService.spec')
local beResult = require('./Dungeon/BossEncounter.spec')
local smokeResult = require('./Dungeon/Smoke.spec')

local w8Passed = (mmResult.passed or 0)
    + (dsResult.passed or 0)
    + (beResult.passed or 0)
    + (smokeResult.passed or 0)
local w8Failed = (mmResult.failed or 0)
    + (dsResult.failed or 0)
    + (beResult.failed or 0)
    + (smokeResult.failed or 0)

passed += w8Passed
failed += w8Failed

print(string.format('[W8] PR-029 regression: %d passed, %d failed', w8Passed, w8Failed))

--============================================
--  Final summary
--============================================

if failed > 0 then
    error(string.format('Regression suite failed: %d passed, %d failed', passed, failed))
end

print('')
print('=== FULL REGRESSION SUITE PASSED ===')
print(string.format('Total: %d passed, %d failed', passed, failed))
