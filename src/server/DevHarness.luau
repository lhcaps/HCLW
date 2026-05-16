local RunService = game:GetService('RunService')
local TestService = game:GetService('TestService')
local Workspace = game:GetService('Workspace')

local GameConfig = require(script.Parent.Parent.Shared.Config.GameConfig)

local ActionGraph = require(script.Parent.Combat.ActionGraph)
local DefenseResolver = require(script.Parent.Combat.DefenseResolver)
local CombatTagService = require(script.Parent.Combat.CombatTagService)
local FeintSystem = require(script.Parent.Combat.FeintSystem)
local MatchmakingService = require(script.Parent.Matchmaking.MatchmakingService)
local DungeonService = require(script.Parent.Dungeon.DungeonService)
local BossEncounter = require(script.Parent.Dungeon.BossEncounter)
local CorruptionService = require(script.Parent.Progression.CorruptionService)
local TelemetryService = require(script.Parent.Services.TelemetryService)
local DisputeTraceService = require(script.Parent.Services.DisputeTraceService)
local AntiAbuseService = require(script.Parent.Services.AntiAbuseService)
local PostureSystem = require(script.Parent.Systems.PostureSystem)
local StaminaSystem = require(script.Parent.Systems.StaminaSystem)
local LocomotionStateMachine = require(script.Parent.Movement.LocomotionStateMachine)
local DodgeSystem = require(script.Parent.Movement.DodgeSystem)

export type HarnessResult = {
    name: string,
    passed: boolean,
    summary: string,
}

local DevHarness = {}

local HARNESS_FOLDER_NAME = 'HCLW_DevHarness'

local function report(result: HarnessResult)
    local line = string.format('[DevHarness] %s: %s', result.name, result.summary)
    if result.passed then
        TestService:Message(line)
        print(line)
    else
        TestService:Error(line)
        warn(line)
    end
end

local function clearHarnessFolder()
    local existing = Workspace:FindFirstChild(HARNESS_FOLDER_NAME)
    if existing then
        existing:Destroy()
    end
end

local function createDummy(name: string, position: Vector3)
    local rootFolder = Workspace:FindFirstChild(HARNESS_FOLDER_NAME)
    if not rootFolder then
        rootFolder = Instance.new('Folder')
        rootFolder.Name = HARNESS_FOLDER_NAME
        rootFolder.Parent = Workspace
    end

    local model = Instance.new('Model')
    model.Name = name
    model.Parent = rootFolder

    local rootPart = Instance.new('Part')
    rootPart.Name = 'HumanoidRootPart'
    rootPart.Size = Vector3.new(2, 2, 1)
    rootPart.Position = position
    rootPart.Anchored = true
    rootPart.Parent = model

    local head = Instance.new('Part')
    head.Name = 'Head'
    head.Size = Vector3.new(2, 1, 1)
    head.Position = position + Vector3.new(0, 2.5, 0)
    head.Anchored = true
    head.Parent = model

    local humanoid = Instance.new('Humanoid')
    humanoid.Parent = model

    model.PrimaryPart = rootPart
    return model
end

local function resetKernelState()
    ActionGraph.clearAll()
    FeintSystem.clearAll()
    CombatTagService.clearAll()
    MatchmakingService.clearAll()
    DungeonService.clearAll()
    BossEncounter.cleanupAllSessions()
    CorruptionService.clearAll()
    TelemetryService.clear()
    DisputeTraceService.clearAll()
    AntiAbuseService.clearAll()
    PostureSystem.clearAll()
    StaminaSystem.clearAll()
    LocomotionStateMachine.clearAll()
    DodgeSystem.clearAll()
end

function DevHarness.spawnWorkspaceDummies()
    clearHarnessFolder()
    local attacker = createDummy('Harness_Attacker', Vector3.new(0, 4, 0))
    local defender = createDummy('Harness_Defender', Vector3.new(6, 4, 0))
    return attacker, defender
end

function DevHarness.runCombatSmoke(): HarnessResult
    resetKernelState()

    local attackerName = 'Harness_Attacker'
    local defenderName = 'Harness_Defender'

    PostureSystem.getOrCreateState(attackerName, 'player_attacker', 'sword_basic')
    PostureSystem.getOrCreateState(defenderName, 'player_defender', 'sword_basic')

    local started = ActionGraph.startMove(attackerName, 'player_attacker', 'sword_basic', 'attack')
    if not started.valid or not started.started then
        return {
            name = 'combat_smoke',
            passed = false,
            summary = 'failed to start action graph move',
        }
    end

    local resolution = DefenseResolver.resolve({
        correlationId = 'dev-harness-combat',
        maxPosture = 100,
        attackerMaxPosture = 100,
        defenderPosture = 100,
        baseDamage = 18,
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

    local posture = PostureSystem.resolveEvent(
        defenderName,
        attackerName,
        'sword_basic',
        resolution.postureEvent or 'perfect_parry',
        { correlationId = 'dev-harness-combat' }
    )

    local attackerState = PostureSystem.getState(attackerName)
    local defenderState = PostureSystem.getState(defenderName)
    if not attackerState or not defenderState then
        return {
            name = 'combat_smoke',
            passed = false,
            summary = 'posture states were not created',
        }
    end

    return {
        name = 'combat_smoke',
        passed = resolution.resolverOutcome == 'perfect_parry' and posture.attackerDelta < 0,
        summary = string.format(
            'outcome=%s attackerPosture=%d defenderPosture=%d',
            resolution.resolverOutcome,
            attackerState.posture,
            defenderState.posture
        ),
    }
end

function DevHarness.runDungeonSmoke(): HarnessResult
    MatchmakingService.clearAll()
    CorruptionService.clearAll()

    local ticketA = MatchmakingService.enqueue('dev_harness_queue', 'player_a', 'studio')
    local ticketB = MatchmakingService.enqueue('dev_harness_queue', 'player_b', 'studio')
    if not ticketA or not ticketB then
        return {
            name = 'dungeon_smoke',
            passed = false,
            summary = 'failed to enqueue harness tickets',
        }
    end

    local allocated = MatchmakingService.allocate('dev_harness_queue', 2)
    if #allocated ~= 2 then
        return {
            name = 'dungeon_smoke',
            passed = false,
            summary = 'failed to allocate two tickets',
        }
    end

    local ok = DungeonService.startRun('dev_harness_run', 'tutorial_depths', {
        { playerId = 'player_a', characterId = 'char_a' },
        { playerId = 'player_b', characterId = 'char_b' },
    })
    if not ok then
        return {
            name = 'dungeon_smoke',
            passed = false,
            summary = 'failed to start tutorial_depths run',
        }
    end

    DungeonService._forcePhase('dev_harness_run', 'in_run')
    DungeonService.triggerEliteEncounter('dev_harness_run')
    DungeonService.completeEliteEncounter('dev_harness_run')
    DungeonService.openBossGate('dev_harness_run')
    DungeonService.completeBossEncounter('dev_harness_run')
    local rewardsApplied, rewardErr, rewardSet = DungeonService.applyRewards('dev_harness_run')

    return {
        name = 'dungeon_smoke',
        passed = rewardsApplied == true and rewardSet ~= nil and rewardErr == nil,
        summary = string.format(
            'rewards=%s corruptionA=%d corruptionB=%d',
            tostring(rewardsApplied),
            CorruptionService.getValue('char_a'),
            CorruptionService.getValue('char_b')
        ),
    }
end

function DevHarness.runBossSmoke(): HarnessResult
    BossEncounter.cleanupAllSessions()

    local created = BossEncounter.createSession(
        'dev_harness_boss',
        'dev_harness_run',
        'silent_verdict_judge',
        1000
    )
    if not created then
        return {
            name = 'boss_smoke',
            passed = false,
            summary = 'failed to create boss session',
        }
    end

    BossEncounter.startEncounter('dev_harness_boss')
    BossEncounter.enterPhase1('dev_harness_boss')
    BossEncounter.triggerPhaseTransition('dev_harness_boss')
    BossEncounter.enterPhase2('dev_harness_boss')
    BossEncounter.onBossDefeated('dev_harness_boss')

    local summary = BossEncounter.buildEncounterSummary('dev_harness_boss')
    return {
        name = 'boss_smoke',
        passed = summary ~= nil and summary.outcome == 'cleared',
        summary = string.format(
            'outcome=%s moveLog=%d',
            summary and summary.outcome or 'missing',
            summary and summary.moveLogCount or 0
        ),
    }
end

function DevHarness.runAll(): { HarnessResult }
    if not RunService:IsStudio() then
        return {
            {
                name = 'dev_harness',
                passed = false,
                summary = 'DevHarness only runs in Studio',
            },
        }
    end

    resetKernelState()

    if GameConfig.debug.devHarness.spawnWorkspaceDummies then
        DevHarness.spawnWorkspaceDummies()
    else
        clearHarnessFolder()
    end

    local results = {
        DevHarness.runCombatSmoke(),
        DevHarness.runDungeonSmoke(),
        DevHarness.runBossSmoke(),
    }

    for _, result in ipairs(results) do
        report(result)
    end

    return results
end

return DevHarness
