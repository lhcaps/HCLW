--[[
    CombatService - authoritative combat router, phase trace broadcaster, and marker-driven hit pipeline.
]]

local Players = if game then game:GetService('Players') else nil
local RunService = if game then game:GetService('RunService') else nil
local Workspace = if game then game:GetService('Workspace') else nil

local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)
local CombatTypes = require(script.Parent.Parent.Parent.Shared.Types.CombatTypes)
local Utils = require(script.Parent.Parent.Parent.Shared.Utils)
local CombatConfig = require(script.Parent.Parent.Parent.Shared.Config.CombatConfig)
local MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)
local ActionDefinitions = require(script.Parent.Parent.Parent.Shared.Combat.ActionDefinitions)
local WeaponConfig = require(script.Parent.Parent.Parent.Shared.Config.WeaponConfig)

local ActionGraph = require(script.Parent.Parent.Combat.ActionGraph)
local CombatTagService = require(script.Parent.Parent.Combat.CombatTagService)
local DefenseResolver = require(script.Parent.Parent.Combat.DefenseResolver)
local FeintSystem = require(script.Parent.Parent.Combat.FeintSystem)
local MoveAccessRules = require(script.Parent.Parent.Parent.Shared.Progression.MoveAccessRules)
local ClassDoctrine = require(script.Parent.Parent.Parent.Shared.Progression.ClassDoctrine)

local AntiAbuseService = require(script.Parent.AntiAbuseService)
local BodyInteractionService = require(script.Parent.BodyInteractionService)
local DisputeTraceService = require(script.Parent.DisputeTraceService)
local TelemetryService = require(script.Parent.TelemetryService)

local DodgeSystem = require(script.Parent.Parent.Movement.DodgeSystem)
local LocomotionStateMachine = require(script.Parent.Parent.Movement.LocomotionStateMachine)
local ParryStateMachine = require(script.Parent.Parent.Systems.ParryStateMachine)
local PostureSystem = require(script.Parent.Parent.Systems.PostureSystem)
local StaminaSystem = require(script.Parent.Parent.Systems.StaminaSystem)

local CombatService = {}

type PendingAttack = {
    attackerId: string,
    weaponId: string,
    moveId: string,
    targetId: string?,
    correlationId: string,
    inputType: string,
    baseDamage: number,
    blockPressure: number,
    postureDamage: number,
    sequenceNumber: number,
    resolved: boolean,
}

local playerWeapons: { [Player]: string } = {}
local playerClasses: { [Player]: string } = {}
local playerBlocking: { [string]: boolean } = {}
local blockReleaseWindows: { [string]: number } = {}
local pendingAttacks: { [string]: PendingAttack } = {}
local queuedAttacks: { [string]: PendingAttack } = {}
local comboStates: { [string]: { step: number, expiresAt: number, lastMoveId: string? } } = {}
local initialized = false
local inputConnection: RBXScriptConnection? = nil
local updateConnection: RBXScriptConnection? = nil
local lastStateBroadcastAt = 0
local STATE_BROADCAST_INTERVAL = 0.12

local INPUT_TIMEOUT_MS = 2000
local REQUIRED_KEYS = { 'playerId', 'sequenceNumber', 'clientTimestamp', 'inputType' }

local function makeResult(
    input: CombatTypes.CombatInput,
    correlationId: string,
    accepted: boolean,
    rejectedReason: CombatTypes.RejectionReason?,
    outcome: string,
    resolverOutcome: CombatTypes.ResolverOutcome?,
    sourceState: CombatTypes.CombatPhase?,
    resultingPhase: CombatTypes.CombatPhase?,
    markerId: string?,
    postureDelta: CombatTypes.PostureDelta?,
    damageDelta: number?,
    staggerApplied: boolean?,
    guardBreakApplied: boolean?
): CombatTypes.CombatInputResult
    local nowMs = os.clock() * 1000
    return {
        sequenceNumber = input.sequenceNumber,
        clientTimestamp = input.clientTimestamp,
        serverTimestamp = nowMs,
        accepted = accepted,
        rejectedReason = rejectedReason,
        outcome = outcome,
        resolverOutcome = resolverOutcome,
        correlationId = correlationId,
        sourceState = sourceState,
        resultingPhase = resultingPhase,
        markerId = markerId,
        postureDelta = postureDelta,
        damageDelta = damageDelta,
        staggerApplied = staggerApplied,
        guardBreakApplied = guardBreakApplied,
        effects = {},
        traceSummary = {
            sequenceNumber = input.sequenceNumber,
            clientTimestamp = input.clientTimestamp,
            serverTimestamp = nowMs,
            correlationId = correlationId,
            rejectionReason = rejectedReason,
            markerId = markerId,
        },
    }
end

local function getCharacterId(player: Player): string?
    local character = player.Character
    if not character then
        return nil
    end
    return character.Name
end

local function getCharacterModelById(characterId: string?): Model?
    if not Workspace or not characterId then
        return nil
    end

    for _, descendant in ipairs(Workspace:GetDescendants()) do
        if descendant:IsA('Model') and descendant.Name == characterId then
            return descendant
        end
    end

    return nil
end

local function getCharacterRootPart(characterId: string?): BasePart?
    local model = getCharacterModelById(characterId)
    if not model then
        return nil
    end

    local root = model:FindFirstChild('HumanoidRootPart')
    if root and root:IsA('BasePart') then
        return root
    end

    return model.PrimaryPart or model:FindFirstChildWhichIsA('BasePart')
end

local function getCharacterHumanoid(characterId: string?): Humanoid?
    local model = getCharacterModelById(characterId)
    if not model then
        return nil
    end

    return model:FindFirstChildOfClass('Humanoid')
end

local function clearCharacterRuntimeState(characterId: string)
    pendingAttacks[characterId] = nil
    queuedAttacks[characterId] = nil
    playerBlocking[characterId] = nil
    blockReleaseWindows[characterId] = nil
    comboStates[characterId] = nil
    ActionGraph.clearState(characterId)
    CombatTagService.clearState(characterId)
    ParryStateMachine.clearState(characterId)
    PostureSystem.clearState(characterId)
    StaminaSystem.clearState(characterId)
    DodgeSystem.clearState(characterId)
    LocomotionStateMachine.clearState(characterId)
    BodyInteractionService.clearState(characterId)
end

local function applyHumanoidDamage(characterId: string, damage: number?): number
    if not damage or damage <= 0 then
        return 0
    end

    local humanoid = getCharacterHumanoid(characterId)
    if not humanoid or humanoid.Health <= 0 then
        return 0
    end

    local appliedDamage = math.min(humanoid.Health, damage)
    humanoid:TakeDamage(damage)
    if humanoid.Health <= 0 then
        BodyInteractionService.markKnocked(characterId)
    end

    return appliedDamage
end

local function getMoveDefinitionForInput(weaponId: string, inputType: string)
    local moveId = ActionDefinitions.getDefaultMoveId(weaponId, inputType :: any)
    if not moveId then
        return nil, nil
    end
    return moveId, ActionDefinitions.getMoveDefinition(weaponId, moveId)
end

local function getAttackBaseDamage(moveDefinition): number
    if moveDefinition.damageProfile.heavy > 0 then
        return moveDefinition.damageProfile.heavy
    end
    return moveDefinition.damageProfile.light
end

local function applyAerialVelocity(
    characterId: string,
    direction: Vector3?,
    forwardSpeed: number,
    verticalVelocity: number?
)
    local root = getCharacterRootPart(characterId)
    if not root then
        return
    end

    local launchDirection = direction
    if not launchDirection or launchDirection.Magnitude <= 0 then
        launchDirection = root.CFrame.LookVector
    end

    local flattened = Vector3.new(launchDirection.X, 0, launchDirection.Z)
    if flattened.Magnitude <= 0 then
        flattened = Vector3.new(0, 0, -1)
    else
        flattened = flattened.Unit
    end

    local currentVelocity = root.AssemblyLinearVelocity
    root.AssemblyLinearVelocity = Vector3.new(
        flattened.X * forwardSpeed,
        verticalVelocity or currentVelocity.Y,
        flattened.Z * forwardSpeed
    )
end

local function clearComboState(characterId: string)
    comboStates[characterId] = nil
end

local function getNextComboStep(characterId: string, weaponId: string): number
    local now = os.clock()
    local comboState = comboStates[characterId]
    local comboLength = ActionDefinitions.getComboLength(weaponId)
    if comboLength <= 1 or not comboState or now > comboState.expiresAt then
        return 1
    end

    if comboState.step >= comboLength then
        return 1
    end

    return comboState.step + 1
end

local function commitComboStep(characterId: string, weaponId: string, moveId: string)
    local comboStep = ActionDefinitions.getComboStepForMove(weaponId, moveId)
    if not comboStep then
        clearComboState(characterId)
        return
    end

    comboStates[characterId] = {
        step = comboStep,
        expiresAt = os.clock() + ActionDefinitions.getComboResetWindow(weaponId),
        lastMoveId = moveId,
    }

    if ActionDefinitions.isFlourishMove(weaponId, moveId) then
        comboStates[characterId].expiresAt = os.clock() + 0.05
    end
end

local function addTempo(characterId: string, amount: number)
    if amount == 0 then
        return
    end
    StaminaSystem.addTempo(characterId, amount)
end

local function makeTracePayload(graphEvent, extra: { [string]: any }?): { [string]: any }
    local payload = {
        eventType = graphEvent and graphEvent.eventType or 'combat_event',
        sourceId = graphEvent and graphEvent.characterId or nil,
        moveId = graphEvent and graphEvent.moveId or nil,
        phase = graphEvent and graphEvent.phase or nil,
        markerId = graphEvent and graphEvent.markerId or nil,
        timestamp = os.clock(),
    }

    if extra then
        for key, value in pairs(extra) do
            payload[key] = value
        end
    end

    return payload
end

function CombatService.broadcastTrace(graphEvent, extra: { [string]: any }?)
    local traceRemote = RemoteRegistry.getRemoteEvent('COMBAT_TRACE')
    traceRemote:FireAllClients(makeTracePayload(graphEvent, extra))
end

local function getDefenseState(characterId: string): CombatTypes.DefenseState
    local postureState = PostureSystem.getPostureState(characterId)
    if postureState == 'guardBroken' then
        return 'guardBroken'
    end
    if postureState == 'staggered' then
        return 'staggered'
    end

    local parryState = ParryStateMachine.getState(characterId)
    if parryState and (parryState.state == 'startup' or parryState.state == 'active') then
        return 'parry'
    end

    local dodgeState = DodgeSystem.getState(characterId)
    if dodgeState and dodgeState.state ~= 'idle' and dodgeState.state ~= 'cooldown' then
        return 'dodge'
    end

    if playerBlocking[characterId] == true then
        return 'block'
    end

    return 'neutral'
end

function CombatService.broadcastStateUpdates(now: number?)
    if not Players or not Workspace then
        return
    end

    local timestamp = now or os.clock()
    if timestamp - lastStateBroadcastAt < STATE_BROADCAST_INTERVAL then
        return
    end
    lastStateBroadcastAt = timestamp

    local characters: { CombatTypes.CharacterCombatState } = {}

    for characterId, postureState in pairs(PostureSystem.getAllStates()) do
        local model = getCharacterModelById(characterId)
        local root = getCharacterRootPart(characterId)
        if model and root then
            local humanoid = model:FindFirstChildOfClass('Humanoid')
            local actionState = ActionGraph.getState(characterId)
            local dodgeState = DodgeSystem.getState(characterId)
            local parryState = ParryStateMachine.getState(characterId)

            table.insert(characters, {
                characterId = characterId,
                health = humanoid and humanoid.Health or 100,
                maxHealth = humanoid and humanoid.MaxHealth or 100,
                posture = postureState.posture,
                maxPosture = postureState.maxPosture,
                combatPhase = actionState and actionState.phase or 'neutral',
                defenseState = getDefenseState(characterId),
                isStaggered = postureState.state == 'staggered',
                isParrying = parryState ~= nil
                    and (parryState.state == 'startup' or parryState.state == 'active'),
                isDodging = dodgeState ~= nil
                    and dodgeState.state ~= 'idle'
                    and dodgeState.state ~= 'cooldown',
                isTagged = CombatTagService.isTagged(characterId, timestamp),
                position = root.Position,
                facingDirection = root.CFrame.LookVector,
            })
        end
    end

    local stateRemote = RemoteRegistry.getRemoteEvent('COMBAT_STATE_UPDATE')
    for _, player in ipairs(Players:GetPlayers()) do
        stateRemote:FireClient(player, {
            playerId = tostring(player.UserId),
            characters = characters,
            events = {},
        })
    end
end

function CombatService.init()
    if initialized then
        return
    end
    initialized = true

    RemoteRegistry.initialize()

    local combatInputRemote = RemoteRegistry.getRemoteEvent('COMBAT_INPUT')
    if inputConnection then
        inputConnection:Disconnect()
    end
    inputConnection = combatInputRemote.OnServerEvent:Connect(function(player, payload)
        CombatService.onCombatInput(player, payload)
    end)

    CombatService.startServerTick()
    TelemetryService.emit('combat_service_initialized', {})
end

function CombatService.startServerTick()
    if not RunService then
        return
    end

    if updateConnection then
        updateConnection:Disconnect()
    end

    updateConnection = RunService.Heartbeat:Connect(function(deltaTime)
        ParryStateMachine.update()
        local graphEvents = ActionGraph.update()
        CombatService.processActionGraphEvents(graphEvents)
        PostureSystem.update(nil, deltaTime)
        CombatTagService.clearExpired()
        CombatService.broadcastStateUpdates()
    end)
end

function CombatService.validateInput(
    player: Player,
    payload: any
): (
    boolean,
    CombatTypes.CombatInput?,
    CombatTypes.RejectionReason?,
    string?
)
    local playerId = tostring(player.UserId)
    local nowMs = os.clock() * 1000
    local correlationId = Utils.generateCorrelationId('combat')

    local shapeValid, shapeReason = AntiAbuseService.validateShape(payload, REQUIRED_KEYS)
    if not shapeValid then
        AntiAbuseService.recordRejection(playerId, 'combat', shapeReason, 'high')
        return false, nil, shapeReason :: any, correlationId
    end

    local characterId = getCharacterId(player)
    if not characterId then
        AntiAbuseService.recordRejection(playerId, 'combat', 'no_character', 'medium')
        return false, nil, 'no_character', correlationId
    end

    local inputTypeValid, inputTypeReason = AntiAbuseService.validateInputType(payload.inputType)
    if not inputTypeValid then
        AntiAbuseService.recordRejection(playerId, 'combat', inputTypeReason, 'medium')
        return false, nil, 'unknown_input', correlationId
    end

    local seqValid, seqReason =
        AntiAbuseService.validateSequence(playerId, payload.sequenceNumber or 0, nowMs)
    if not seqValid then
        AntiAbuseService.recordRejection(playerId, 'combat', seqReason, 'medium')
        return false, nil, 'unknown_input', correlationId
    end

    local abuseOkay, abuseReason, isAnomaly = AntiAbuseService.check('combat', playerId, nowMs)
    if not abuseOkay then
        TelemetryService.emit('combat_abuse_rejected', {
            playerId = playerId,
            reason = abuseReason,
            isAnomaly = isAnomaly,
            anomalyScore = AntiAbuseService.getAnomalyScore(playerId),
            correlationId = correlationId,
        })
        AntiAbuseService.recordRejection(playerId, 'combat', abuseReason, 'high')
        return false, nil, abuseReason :: any, correlationId
    end

    if nowMs - payload.clientTimestamp > INPUT_TIMEOUT_MS then
        AntiAbuseService.recordRejection(playerId, 'combat', 'input_timeout', 'low')
        return false, nil, 'input_timeout', correlationId
    end

    local input: CombatTypes.CombatInput = {
        playerId = payload.playerId,
        sequenceNumber = payload.sequenceNumber,
        clientTimestamp = payload.clientTimestamp,
        inputType = payload.inputType,
        attackIndex = payload.attackIndex,
        comboStep = payload.comboStep,
        parryDirection = payload.parryDirection,
        dodgeDirection = payload.dodgeDirection,
        targetId = payload.targetId,
        cancelSource = payload.cancelSource,
        actionId = payload.actionId,
        phaseHint = payload.phaseHint,
        clientCorrelationId = payload.clientCorrelationId,
    }

    return true, input, nil, correlationId
end

local function resolveDodgeDirection(direction: string?): Vector3
    if direction == 'forward' then
        return Vector3.new(0, 0, -1)
    end
    if direction == 'left' then
        return Vector3.new(-1, 0, 0)
    end
    if direction == 'right' then
        return Vector3.new(1, 0, 0)
    end
    return Vector3.new(0, 0, 1)
end

local function applyGroundDodgeVelocity(characterId: string, direction: Vector3)
    local root = getCharacterRootPart(characterId)
    if not root then
        return
    end

    local flattenedDirection = Vector3.new(direction.X, 0, direction.Z)
    if flattenedDirection.Magnitude <= 0 then
        flattenedDirection = Vector3.new(0, 0, 1)
    else
        flattenedDirection = flattenedDirection.Unit
    end

    local currentVelocity = root.AssemblyLinearVelocity
    local currentHorizontalSpeed = Vector3.new(currentVelocity.X, 0, currentVelocity.Z).Magnitude
    local dodgeTravelSpeed = MovementConfig.dodge.distance
        / math.max(MovementConfig.dodge.travel, 0.01)
    local launchSpeed = math.max(
        dodgeTravelSpeed,
        currentHorizontalSpeed * MovementConfig.dodge.momentumCarry
    )

    root.AssemblyLinearVelocity = Vector3.new(
        flattenedDirection.X * launchSpeed,
        currentVelocity.Y,
        flattenedDirection.Z * launchSpeed
    )
end

local function isBlockReleaseOpen(characterId: string, now: number?): boolean
    local expiresAt = blockReleaseWindows[characterId]
    local timestamp = now or os.clock()
    if not expiresAt then
        return false
    end

    if timestamp > expiresAt then
        blockReleaseWindows[characterId] = nil
        return false
    end

    return true
end

local function getParryQuality(characterId: string): ('perfect' | 'normal')?
    local parryState = ParryStateMachine.getState(characterId)
    if not parryState or parryState.state ~= 'active' or not parryState.isInParryWindow then
        return nil
    end

    local elapsed = os.clock() - parryState.stateStartTime
    local perfectWindow = CombatConfig.parry.activeWindow * 0.35
    if elapsed <= perfectWindow then
        return 'perfect'
    end

    return 'normal'
end

function CombatService.resolveAttackAgainstTarget(attack: PendingAttack, markerId: string?)
    local defenderId = attack.targetId
    if not defenderId then
        DisputeTraceService.append(attack.correlationId, 'attack_whiffed', {
            attackerId = attack.attackerId,
            moveId = attack.moveId,
            reason = 'no_target',
        }, {
            sequenceNumber = attack.sequenceNumber,
            rejectionReason = 'no_target',
        })
        DisputeTraceService.recordOutcome(attack.correlationId, 'whiffed', false)
        TelemetryService.emit('combat_attack_whiff', {
            correlationId = attack.correlationId,
            attackerId = attack.attackerId,
            moveId = attack.moveId,
        })
        return
    end

    local defenderPosture = PostureSystem.getOrCreateState(defenderId, defenderId, attack.weaponId)
    local attackerPosture =
        PostureSystem.getOrCreateState(attack.attackerId, attack.attackerId, attack.weaponId)
    local parryQuality = getParryQuality(defenderId)
    local dodgeClean = not DodgeSystem.canBeHit(defenderId)
    local blockActive = playerBlocking[defenderId] == true

    local resolution = DefenseResolver.resolve({
        correlationId = attack.correlationId,
        attackerId = attack.attackerId,
        defenderId = defenderId,
        maxPosture = defenderPosture.maxPosture,
        attackerMaxPosture = attackerPosture.maxPosture,
        defenderPosture = defenderPosture.posture,
        baseDamage = attack.baseDamage,
        blockPressure = attack.blockPressure,
        postureDamage = attack.postureDamage,
        sourceState = 'active',
        currentPhase = ActionGraph.getCurrentPhase(attack.attackerId),
        legalPhase = ActionGraph.getCurrentPhase(attack.attackerId) == 'active',
        legalSourceState = true,
        validTarget = true,
        cooldownActive = false,
        parryQuality = parryQuality,
        blockActive = blockActive,
        dodgeClean = dodgeClean,
        defenderState = defenderPosture.state,
        timingQuality = parryQuality or (dodgeClean and 'evade' or 'normal'),
        blockDamageMultiplier = 1 - CombatConfig.block.damageReduction,
    })

    if not resolution.accepted or not resolution.postureEvent then
        DisputeTraceService.append(
            attack.correlationId,
            'defense_rejected',
            resolution.logPayload,
            {
                rejectionReason = resolution.rejectionReason,
            }
        )
        TelemetryService.emit('combat_resolution_rejected', resolution.logPayload)
        return
    end

    local postureResult = PostureSystem.resolveEvent(
        defenderId,
        attack.attackerId,
        attack.weaponId,
        resolution.postureEvent,
        { correlationId = attack.correlationId }
    )
    local appliedDamage = applyHumanoidDamage(defenderId, resolution.damageDelta)

    if resolution.resolverOutcome == 'hit_taken' or resolution.resolverOutcome == 'block' then
        addTempo(attack.attackerId, CombatConfig.tempo.lightHitGain)
    elseif
        resolution.resolverOutcome == 'stagger' or resolution.resolverOutcome == 'guard_break'
    then
        addTempo(attack.attackerId, CombatConfig.tempo.flourishGain)
    elseif
        resolution.resolverOutcome == 'perfect_parry'
        or resolution.resolverOutcome == 'parry'
        or resolution.resolverOutcome == 'clean_evade'
    then
        addTempo(defenderId, CombatConfig.tempo.defensiveGain)
    end

    if ActionDefinitions.isFlourishMove(attack.weaponId, attack.moveId) then
        addTempo(attack.attackerId, CombatConfig.tempo.flourishGain)
    end

    if parryQuality then
        ParryStateMachine.onParryHit(defenderId, attack.attackerId)
        TelemetryService.emitParry(
            defenderId,
            parryQuality,
            attack.attackerId,
            attack.correlationId
        )
    end

    if postureResult.triggeredGuardBreak then
        playerBlocking[defenderId] = false
        TelemetryService.emitGuardBreak(
            defenderId,
            attack.correlationId,
            defenderPosture.posture,
            postureResult.defenderDelta
        )
    end

    CombatTagService.touch(attack.attackerId, defenderId)
    CombatTagService.touch(defenderId, attack.attackerId)

    TelemetryService.emitCombatTagTransition(
        attack.attackerId,
        'touch',
        defenderId,
        nil,
        attack.correlationId
    )
    TelemetryService.emitCombatTagTransition(
        defenderId,
        'touch',
        attack.attackerId,
        nil,
        attack.correlationId
    )

    DisputeTraceService.append(attack.correlationId, 'defense_resolved', {
        attackerId = attack.attackerId,
        defenderId = defenderId,
        moveId = attack.moveId,
        markerId = markerId,
        outcome = resolution.resolverOutcome,
        damageDelta = appliedDamage,
        postureDelta = resolution.postureDelta,
        staggerApplied = postureResult.triggeredStagger or resolution.staggerApplied,
        guardBreakApplied = postureResult.triggeredGuardBreak or resolution.guardBreakApplied,
    })
    DisputeTraceService.recordOutcome(attack.correlationId, resolution.resolverOutcome, false)

    TelemetryService.emit('combat_resolved', {
        correlationId = attack.correlationId,
        outcome = resolution.resolverOutcome,
        markerId = markerId,
    })

    TelemetryService.emitResolution(
        attack.attackerId,
        defenderId,
        resolution.resolverOutcome,
        appliedDamage,
        postureResult.attackerDelta,
        postureResult.defenderDelta,
        postureResult.triggeredStagger or resolution.staggerApplied,
        postureResult.triggeredGuardBreak or resolution.guardBreakApplied,
        attack.correlationId
    )

    CombatService.broadcastTrace(nil, {
        eventType = 'combat_resolved',
        correlationId = attack.correlationId,
        sourceId = attack.attackerId,
        targetId = defenderId,
        moveId = attack.moveId,
        markerId = markerId,
        resolverOutcome = resolution.resolverOutcome,
        damageDelta = appliedDamage,
        postureDelta = {
            attacker = postureResult.attackerDelta,
            defender = postureResult.defenderDelta,
        },
        staggerApplied = postureResult.triggeredStagger or resolution.staggerApplied,
        guardBreakApplied = postureResult.triggeredGuardBreak or resolution.guardBreakApplied,
        resultingPhase = ActionGraph.getCurrentPhase(attack.attackerId),
    })
end

function CombatService.processActionGraphEvents(events)
    for _, graphEvent in ipairs(events) do
        if graphEvent.eventType == 'queued_move_started' then
            local queued = queuedAttacks[graphEvent.characterId]
            if queued then
                queued.moveId = graphEvent.moveId or queued.moveId
                pendingAttacks[graphEvent.characterId] = queued
                queuedAttacks[graphEvent.characterId] = nil
            end
        end

        if graphEvent.eventType == 'marker' then
            if graphEvent.windowKind == 'hit' then
                local attack = pendingAttacks[graphEvent.characterId]
                if attack and not attack.resolved and attack.moveId == graphEvent.moveId then
                    attack.resolved = true
                    CombatService.resolveAttackAgainstTarget(attack, graphEvent.markerId)
                    pendingAttacks[graphEvent.characterId] = nil
                end
            elseif graphEvent.windowKind == 'hit_close' then
                pendingAttacks[graphEvent.characterId] = nil
            end
        end

        if
            graphEvent.eventType == 'phase_changed'
            or graphEvent.eventType == 'queued_move_started'
        then
            CombatService.broadcastTrace(graphEvent, {
                correlationId = pendingAttacks[graphEvent.characterId]
                        and pendingAttacks[graphEvent.characterId].correlationId
                    or nil,
                resultingPhase = graphEvent.phase,
            })
        elseif graphEvent.eventType == 'marker' then
            CombatService.broadcastTrace(graphEvent, {
                resultingPhase = graphEvent.phase,
            })
        end
    end
end

local function startDirectedMove(
    characterId: string,
    playerId: string,
    weaponId: string,
    classId: string,
    sourceState: CombatTypes.CombatPhase?,
    input: CombatTypes.CombatInput,
    correlationId: string,
    moveId: string,
    moveDefinition
): CombatTypes.CombatInputResult
    local actionState = ActionGraph.getState(characterId)
    if
        actionState
        and actionState.phase ~= 'neutral'
        and actionState.phase ~= 'exit'
        and actionState.queuedMoveId ~= nil
    then
        return makeResult(
            input,
            correlationId,
            true,
            nil,
            'attack_buffered',
            'none',
            sourceState,
            actionState.phase :: any,
            actionState.currentMarkerId,
            nil,
            nil,
            false,
            false
        )
    end

    if moveDefinition.tags then
        local tagCheck = MoveAccessRules.checkMoveTags(classId, moveDefinition.tags)
        if not tagCheck.allAllowed and #tagCheck.deniedTags > 0 then
            TelemetryService.emit('doctrine_violation', {
                playerId = playerId,
                characterId = characterId,
                classId = classId,
                deniedTags = tagCheck.deniedTags,
                moveId = moveDefinition.id,
            })
            return makeResult(
                input,
                correlationId,
                false,
                'doctrine_violation',
                'attack_rejected',
                'none',
                sourceState,
                ActionGraph.getCurrentPhase(characterId) :: any,
                nil,
                nil,
                nil,
                false,
                false
            )
        end
    end

    if not StaminaSystem.consumeStamina(characterId, moveDefinition.staminaCost) then
        return makeResult(
            input,
            correlationId,
            false,
            'insufficient_stamina',
            'attack_rejected',
            'none',
            sourceState,
            ActionGraph.getCurrentPhase(characterId) :: any,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    local started =
        ActionGraph.startMoveById(characterId, playerId, weaponId, moveId, input.inputType)
    if not started.valid then
        StaminaSystem.restoreStamina(characterId, moveDefinition.staminaCost)
        return makeResult(
            input,
            correlationId,
            false,
            started.reason :: any,
            'attack_rejected',
            'none',
            sourceState,
            ActionGraph.getCurrentPhase(characterId) :: any,
            started.markerId,
            nil,
            nil,
            false,
            false
        )
    end

    local pending: PendingAttack = {
        attackerId = characterId,
        weaponId = weaponId,
        moveId = started.moveId or moveId,
        targetId = input.targetId,
        correlationId = correlationId,
        inputType = input.inputType,
        baseDamage = getAttackBaseDamage(moveDefinition),
        blockPressure = moveDefinition.blockPressure,
        postureDamage = moveDefinition.postureDamage,
        sequenceNumber = input.sequenceNumber,
        resolved = false,
    }

    if started.queued then
        queuedAttacks[characterId] = pending
    else
        pendingAttacks[characterId] = pending
    end

    if input.inputType == 'attack' then
        commitComboStep(characterId, weaponId, moveId)
    else
        clearComboState(characterId)
    end

    TelemetryService.emit('combat_attack_intent', {
        correlationId = correlationId,
        weaponId = weaponId,
        moveId = started.moveId or moveId,
        queued = started.queued,
        accepted = true,
    })

    CombatService.broadcastTrace(nil, {
        eventType = started.queued and 'attack_queued' or 'attack_started',
        correlationId = correlationId,
        sourceId = characterId,
        moveId = started.moveId or moveId,
        sourceState = sourceState,
        resultingPhase = started.resultingPhase,
        markerId = started.markerId,
    })

    return makeResult(
        input,
        correlationId,
        true,
        nil,
        started.queued and 'attack_queued' or 'attack_started',
        'none',
        sourceState,
        started.resultingPhase :: any,
        started.markerId,
        nil,
        nil,
        false,
        false
    )
end

function CombatService.onCombatInput(player: Player, payload: any)
    local valid, input, reason, correlationId = CombatService.validateInput(player, payload)
    local safeCorrelationId = correlationId or Utils.generateCorrelationId('combat')

    if not valid or not input then
        local fallbackInput = {
            sequenceNumber = type(payload) == 'table' and payload.sequenceNumber or 0,
            clientTimestamp = type(payload) == 'table' and payload.clientTimestamp or 0,
        } :: CombatTypes.CombatInput

        DisputeTraceService.append(safeCorrelationId, 'input_rejected', {
            reason = reason,
            playerId = type(payload) == 'table' and payload.playerId or nil,
            inputType = type(payload) == 'table' and payload.inputType or nil,
        }, {
            clientTimestamp = type(payload) == 'table' and payload.clientTimestamp or 0,
            sequenceNumber = type(payload) == 'table' and payload.sequenceNumber or 0,
            rejectionReason = reason,
        })
        DisputeTraceService.recordOutcome(safeCorrelationId, 'rejected', true)

        CombatService.sendResult(
            player,
            makeResult(
                fallbackInput,
                safeCorrelationId,
                false,
                reason,
                'none',
                'none',
                nil,
                nil,
                nil,
                nil,
                nil,
                false,
                false
            )
        )
        return
    end

    DisputeTraceService.append(safeCorrelationId, 'input_received', {
        playerId = input.playerId,
        inputType = input.inputType,
        characterId = getCharacterId(player),
    }, {
        clientTimestamp = input.clientTimestamp,
        sequenceNumber = input.sequenceNumber,
    })

    local result = CombatService.routeInput(player, input, safeCorrelationId)
    CombatService.sendResult(player, result)
end

function CombatService.routeInput(
    player: Player,
    input: CombatTypes.CombatInput,
    correlationId: string
): CombatTypes.CombatInputResult
    local characterId = getCharacterId(player)
    if not characterId then
        return makeResult(
            input,
            correlationId,
            false,
            'no_character',
            'none',
            'none',
            nil,
            nil,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    local playerId = tostring(player.UserId)
    local weaponId = playerWeapons[player] or 'sword_basic'
    local classId = playerClasses[player] or 'vanguard'
    local actionState = ActionGraph.getOrCreateState(characterId, playerId, weaponId)
    local sourceState = actionState.phase :: any

    if
        input.inputType == 'attack'
        or input.inputType == 'heavy_attack'
        or input.inputType == 'air_attack'
        or input.inputType == 'downslam'
    then
        local moveId = nil
        if input.inputType == 'attack' then
            local comboStep = getNextComboStep(characterId, weaponId)
            moveId = ActionDefinitions.getComboMoveId(weaponId, comboStep)
        else
            moveId = ActionDefinitions.getDefaultMoveId(weaponId, input.inputType :: any)
        end

        local moveDefinition = moveId and ActionDefinitions.getMoveDefinition(weaponId, moveId)
            or nil
        if not moveId or not moveDefinition then
            return makeResult(
                input,
                correlationId,
                false,
                'unknown_move',
                'attack_rejected',
                'none',
                sourceState,
                actionState.phase :: any,
                nil,
                nil,
                nil,
                false,
                false
            )
        end

        if input.inputType == 'air_attack' or input.inputType == 'downslam' then
            local locomotionState = LocomotionStateMachine.getCurrentState(characterId)
            if locomotionState ~= 'airborne' and locomotionState ~= 'airDash' then
                return makeResult(
                    input,
                    correlationId,
                    false,
                    'airborne_required',
                    'attack_rejected',
                    'none',
                    sourceState,
                    actionState.phase :: any,
                    nil,
                    nil,
                    nil,
                    false,
                    false
                )
            end
        end

        local result = startDirectedMove(
            characterId,
            playerId,
            weaponId,
            classId,
            sourceState,
            input,
            correlationId,
            moveId,
            moveDefinition
        )

        if result.accepted and input.inputType == 'air_attack' then
            applyAerialVelocity(
                characterId,
                getCharacterRootPart(characterId)
                        and getCharacterRootPart(characterId).CFrame.LookVector
                    or nil,
                CombatConfig.aerial.attackForwardVelocity
            )
        elseif result.accepted and input.inputType == 'downslam' then
            applyAerialVelocity(
                characterId,
                getCharacterRootPart(characterId)
                        and getCharacterRootPart(characterId).CFrame.LookVector
                    or nil,
                CombatConfig.aerial.downslamForwardVelocity,
                -CombatConfig.aerial.downslamDownwardVelocity
            )
        end

        return result
    end

    if input.inputType == 'vent' then
        if not StaminaSystem.spendTempo(characterId, CombatConfig.tempo.ventCost) then
            return makeResult(
                input,
                correlationId,
                false,
                'insufficient_tempo',
                'vent_rejected',
                'none',
                sourceState,
                actionState.phase :: any,
                nil,
                nil,
                nil,
                false,
                false
            )
        end

        StaminaSystem.restoreStamina(characterId, CombatConfig.tempo.ventStaminaRestore)
        PostureSystem.forceRecover(
            characterId,
            CombatConfig.tempo.ventPostureFloorPercent,
            'vent_escape'
        )
        ActionGraph.clearState(characterId)
        ActionGraph.getOrCreateState(characterId, playerId, weaponId)
        pendingAttacks[characterId] = nil
        queuedAttacks[characterId] = nil
        clearComboState(characterId)

        CombatService.broadcastTrace(nil, {
            eventType = 'vent_used',
            sourceId = characterId,
            correlationId = correlationId,
        })

        TelemetryService.emit('combat_vent', {
            characterId = characterId,
            correlationId = correlationId,
            tempoSpent = CombatConfig.tempo.ventCost,
        })

        return makeResult(
            input,
            correlationId,
            true,
            nil,
            'vent_used',
            'none',
            sourceState,
            ActionGraph.getCurrentPhase(characterId) :: any,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    if input.inputType == 'interact' then
        if actionState.phase ~= 'neutral' then
            return makeResult(
                input,
                correlationId,
                false,
                'invalid_context',
                'interact_rejected',
                'none',
                sourceState,
                actionState.phase :: any,
                nil,
                nil,
                nil,
                false,
                false
            )
        end

        local interacted, outcome, resolvedTarget =
            BodyInteractionService.tryInteract(characterId, input.targetId)
        if interacted then
            CombatService.broadcastTrace(nil, {
                eventType = outcome,
                sourceId = characterId,
                targetId = resolvedTarget,
                correlationId = correlationId,
            })
        end
        return makeResult(
            input,
            correlationId,
            interacted,
            if interacted then nil else outcome :: any,
            interacted and outcome or 'interact_rejected',
            'none',
            sourceState,
            actionState.phase :: any,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    if input.inputType == 'carry_body' then
        if actionState.phase ~= 'neutral' then
            return makeResult(
                input,
                correlationId,
                false,
                'invalid_context',
                'carry_rejected',
                'none',
                sourceState,
                actionState.phase :: any,
                nil,
                nil,
                nil,
                false,
                false
            )
        end

        local carried, outcome, resolvedTarget =
            BodyInteractionService.carryBody(characterId, input.targetId)
        if carried then
            CombatService.broadcastTrace(nil, {
                eventType = outcome,
                sourceId = characterId,
                targetId = resolvedTarget,
                correlationId = correlationId,
            })
        end
        return makeResult(
            input,
            correlationId,
            carried,
            if carried then nil else outcome :: any,
            carried and outcome or 'carry_rejected',
            'none',
            sourceState,
            actionState.phase :: any,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    if input.inputType == 'grip_body' then
        if actionState.phase ~= 'neutral' then
            return makeResult(
                input,
                correlationId,
                false,
                'invalid_context',
                'grip_rejected',
                'none',
                sourceState,
                actionState.phase :: any,
                nil,
                nil,
                nil,
                false,
                false
            )
        end

        local gripped, outcome, resolvedTarget =
            BodyInteractionService.gripBody(characterId, input.targetId)
        if gripped then
            CombatService.broadcastTrace(nil, {
                eventType = outcome,
                sourceId = characterId,
                targetId = resolvedTarget,
                correlationId = correlationId,
            })
        end
        return makeResult(
            input,
            correlationId,
            gripped,
            if gripped then nil else outcome :: any,
            gripped and outcome or 'grip_rejected',
            'none',
            sourceState,
            actionState.phase :: any,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    if input.inputType == 'parry' then
        if not StaminaSystem.consumeStamina(characterId, CombatConfig.stamina.parryCost) then
            return makeResult(
                input,
                correlationId,
                false,
                'insufficient_stamina',
                'parry_rejected',
                'none',
                sourceState,
                actionState.phase :: any,
                nil,
                nil,
                nil,
                false,
                false
            )
        end

        local parryStarted =
            ParryStateMachine.startParry(characterId, playerId, input.parryDirection or 'high')
        if parryStarted.valid then
            addTempo(characterId, CombatConfig.tempo.defensiveGain * 0.35)
        end
        TelemetryService.emit('combat_parry_intent', {
            correlationId = correlationId,
            accepted = parryStarted.valid,
        })
        return makeResult(
            input,
            correlationId,
            parryStarted.valid,
            parryStarted.reason :: any,
            parryStarted.valid and 'parry_started' or 'parry_rejected',
            'none',
            sourceState,
            actionState.phase :: any,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    if input.inputType == 'dodge' then
        local staminaCost = DodgeSystem.getStaminaCost('light')
        if not StaminaSystem.consumeStamina(characterId, staminaCost) then
            return makeResult(
                input,
                correlationId,
                false,
                'insufficient_stamina',
                'dodge_rejected',
                'none',
                sourceState,
                actionState.phase :: any,
                nil,
                nil,
                nil,
                false,
                false
            )
        end

        local dodgeDirection = resolveDodgeDirection(input.dodgeDirection)
        local dodgeStarted = DodgeSystem.startDodge(
            characterId,
            playerId,
            'light',
            dodgeDirection,
            { sourceNode = 'Neutral', weaponId = weaponId }
        )
        if not dodgeStarted.valid then
            StaminaSystem.restoreStamina(characterId, staminaCost)
        else
            applyGroundDodgeVelocity(characterId, dodgeDirection)
            addTempo(characterId, CombatConfig.tempo.movementGain)
        end
        TelemetryService.emit('combat_dodge_intent', {
            correlationId = correlationId,
            accepted = dodgeStarted.valid,
        })
        return makeResult(
            input,
            correlationId,
            dodgeStarted.valid,
            dodgeStarted.reason :: any,
            dodgeStarted.valid and 'dodge_started' or 'dodge_rejected',
            'none',
            sourceState,
            actionState.phase :: any,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    if input.inputType == 'dodge_cancel' then
        local source = input.cancelSource or 'attack'
        local sourceNode = 'Recovery'

        if source == 'parry' then
            if not ParryStateMachine.canDodgeFromParryRecovery(characterId) then
                return makeResult(
                    input,
                    correlationId,
                    false,
                    'wrong_phase',
                    'cancel_rejected',
                    'none',
                    sourceState,
                    actionState.phase :: any,
                    nil,
                    nil,
                    nil,
                    false,
                    false
                )
            end
            sourceNode = 'ParryRecovery'
        elseif source == 'block' then
            if not isBlockReleaseOpen(characterId) then
                return makeResult(
                    input,
                    correlationId,
                    false,
                    'wrong_phase',
                    'cancel_rejected',
                    'none',
                    sourceState,
                    actionState.phase :: any,
                    nil,
                    nil,
                    nil,
                    false,
                    false
                )
            end
            sourceNode = 'BlockRelease'
        elseif source == 'feint' then
            sourceNode = 'Feint'
        elseif actionState.phase == 'lateRecovery' then
            sourceNode = 'LateRecovery'
        elseif actionState.phase == 'active' then
            sourceNode = 'Active'
        elseif actionState.phase == 'commit' then
            sourceNode = 'Commit'
        else
            sourceNode = 'Recovery'
        end

        local canCancel, cancelReason = ActionGraph.canDodgeCancel(characterId, sourceNode)
        if not canCancel then
            return makeResult(
                input,
                correlationId,
                false,
                cancelReason :: any,
                'cancel_rejected',
                'none',
                sourceState,
                actionState.phase :: any,
                nil,
                nil,
                nil,
                false,
                false
            )
        end

        local cancelCost =
            DodgeSystem.getCancelStaminaCost(source :: any, 'light', weaponId, characterId)
        if not StaminaSystem.consumeStamina(characterId, cancelCost) then
            return makeResult(
                input,
                correlationId,
                false,
                'cancel_insufficient_stamina',
                'cancel_rejected',
                'none',
                sourceState,
                actionState.phase :: any,
                nil,
                nil,
                nil,
                false,
                false
            )
        end

        local cancelDirection = resolveDodgeDirection(input.dodgeDirection)
        local cancelStarted = DodgeSystem.startCancelDodge(
            characterId,
            playerId,
            'light',
            cancelDirection,
            sourceNode,
            weaponId
        )
        if not cancelStarted.valid then
            StaminaSystem.restoreStamina(characterId, cancelCost)
        else
            blockReleaseWindows[characterId] = nil
            applyGroundDodgeVelocity(characterId, cancelDirection)
        end

        TelemetryService.emitDodgeCancel(
            characterId,
            cancelStarted.valid,
            cancelStarted.reason :: any,
            sourceNode,
            correlationId
        )

        local cancelResolverOutcome: CombatTypes.ResolverOutcome = if cancelStarted.valid
            then 'clean_evade'
            else 'none'

        return makeResult(
            input,
            correlationId,
            cancelStarted.valid,
            cancelStarted.reason :: any,
            cancelStarted.valid and 'cancel_dodged' or 'cancel_rejected',
            cancelResolverOutcome,
            sourceState,
            actionState.phase :: any,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    if input.inputType == 'feint' then
        local feinted, feintReason = FeintSystem.tryFeint(characterId, function(amount)
            return StaminaSystem.consumeStamina(characterId, amount)
        end)

        if feinted then
            ActionGraph.forcePhase(characterId, 'exit')
            pendingAttacks[characterId] = nil
            DodgeSystem.registerFeintWindow(characterId, playerId)
            CombatService.broadcastTrace(nil, {
                eventType = 'feint_accepted',
                correlationId = correlationId,
                sourceId = characterId,
                sourceState = sourceState,
                resultingPhase = 'exit',
                markerId = ActionGraph.getState(characterId) and (
                    ActionGraph.getState(characterId) :: any
                ).currentMarkerId or nil,
            })
        end

        TelemetryService.emitFeint(
            characterId,
            feinted,
            if feinted then nil else feintReason :: any,
            correlationId
        )

        return makeResult(
            input,
            correlationId,
            feinted,
            feintReason :: any,
            feinted and 'feint_accepted' or 'feint_rejected',
            'none',
            sourceState,
            ActionGraph.getCurrentPhase(characterId) :: any,
            ActionGraph.getState(characterId)
                    and (ActionGraph.getState(characterId) :: any).currentMarkerId
                or nil,
            nil,
            nil,
            false,
            false
        )
    end

    if input.inputType == 'block' or input.inputType == 'block_on' then
        playerBlocking[characterId] = true
        blockReleaseWindows[characterId] = nil
        return makeResult(
            input,
            correlationId,
            true,
            nil,
            'block_on',
            'none',
            sourceState,
            actionState.phase :: any,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    if input.inputType == 'block_off' then
        if playerBlocking[characterId] then
            blockReleaseWindows[characterId] = os.clock()
                + MovementConfig.dodge.blockReleaseCancelWindow
        end
        playerBlocking[characterId] = false
        return makeResult(
            input,
            correlationId,
            true,
            nil,
            'block_off',
            'none',
            sourceState,
            actionState.phase :: any,
            nil,
            nil,
            nil,
            false,
            false
        )
    end

    return makeResult(
        input,
        correlationId,
        false,
        'unknown_input',
        'none',
        'none',
        sourceState,
        nil,
        nil,
        nil,
        nil,
        false,
        false
    )
end

function CombatService.sendResult(player: Player, result: CombatTypes.CombatInputResult)
    local resultRemote = RemoteRegistry.getRemoteEvent('COMBAT_RESULT')
    resultRemote:FireClient(player, result)
end

local function queueAttackInternal(
    attackerId: string,
    playerId: string,
    weaponId: string,
    inputType: 'attack' | 'heavy_attack',
    targetId: string?,
    sequenceNumber: number,
    correlationId: string
): (boolean, string?)
    local moveId, moveDefinition = getMoveDefinitionForInput(weaponId, inputType)
    if not moveId or not moveDefinition then
        return false, 'unknown_move'
    end

    StaminaSystem.getOrCreateState(attackerId, playerId)
    if not StaminaSystem.consumeStamina(attackerId, moveDefinition.staminaCost) then
        return false, 'insufficient_stamina'
    end

    local started = ActionGraph.startMove(attackerId, playerId, weaponId, inputType)
    if not started.valid then
        StaminaSystem.restoreStamina(attackerId, moveDefinition.staminaCost)
        return false, started.reason or 'attack_rejected'
    end

    local pending: PendingAttack = {
        attackerId = attackerId,
        weaponId = weaponId,
        moveId = started.moveId or moveId,
        targetId = targetId,
        correlationId = correlationId,
        inputType = inputType,
        baseDamage = getAttackBaseDamage(moveDefinition),
        blockPressure = moveDefinition.blockPressure,
        postureDamage = moveDefinition.postureDamage,
        sequenceNumber = sequenceNumber,
        resolved = false,
    }

    if started.queued then
        queuedAttacks[attackerId] = pending
    else
        pendingAttacks[attackerId] = pending
    end

    TelemetryService.emit('combat_attack_intent', {
        correlationId = correlationId,
        weaponId = weaponId,
        moveId = started.moveId,
        queued = started.queued,
        accepted = true,
        synthetic = true,
        sourceId = attackerId,
        targetId = targetId,
    })

    CombatService.broadcastTrace(nil, {
        eventType = started.queued and 'attack_queued' or 'attack_started',
        correlationId = correlationId,
        sourceId = attackerId,
        targetId = targetId,
        moveId = started.moveId,
        resultingPhase = started.resultingPhase,
        markerId = started.markerId,
        synthetic = true,
    })

    return true, nil
end

function CombatService.queueSyntheticAttack(
    attackerId: string,
    targetId: string?,
    weaponId: string?,
    inputType: 'attack' | 'heavy_attack'?
): (boolean, string?)
    local resolvedWeaponId = weaponId or 'sword_basic'
    local resolvedInputType = inputType or 'attack'

    ActionGraph.getOrCreateState(attackerId, attackerId, resolvedWeaponId)
    PostureSystem.getOrCreateState(attackerId, attackerId, resolvedWeaponId)
    StaminaSystem.getOrCreateState(attackerId, attackerId)

    return queueAttackInternal(
        attackerId,
        attackerId,
        resolvedWeaponId,
        resolvedInputType,
        targetId,
        0,
        Utils.generateCorrelationId('npc')
    )
end

function CombatService.startSyntheticParry(
    characterId: string,
    direction: 'left' | 'right' | 'high' | 'low'?
): (boolean, string?)
    StaminaSystem.getOrCreateState(characterId, characterId)
    if not StaminaSystem.consumeStamina(characterId, CombatConfig.stamina.parryCost) then
        return false, 'insufficient_stamina'
    end

    local started = ParryStateMachine.startParry(characterId, characterId, direction or 'high')
    if not started.valid then
        StaminaSystem.restoreStamina(characterId, CombatConfig.stamina.parryCost)
    end
    return started.valid, started.reason
end

function CombatService.startSyntheticDodge(
    characterId: string,
    direction: 'forward' | 'backward' | 'left' | 'right'?
): (boolean, string?)
    local resolvedDirection = direction or 'backward'
    StaminaSystem.getOrCreateState(characterId, characterId)
    LocomotionStateMachine.getOrCreateState(characterId, characterId)
    DodgeSystem.getOrCreateState(characterId, characterId)

    local staminaCost = DodgeSystem.getStaminaCost('light')
    if not StaminaSystem.consumeStamina(characterId, staminaCost) then
        return false, 'insufficient_stamina'
    end

    local started = DodgeSystem.startDodge(
        characterId,
        characterId,
        'light',
        resolveDodgeDirection(resolvedDirection),
        { sourceNode = 'Neutral', weaponId = 'sword_basic' }
    )
    if not started.valid then
        StaminaSystem.restoreStamina(characterId, staminaCost)
    end
    return started.valid, started.reason
end

function CombatService.setSyntheticBlockState(characterId: string, active: boolean)
    playerBlocking[characterId] = active
    if active then
        blockReleaseWindows[characterId] = nil
    else
        blockReleaseWindows[characterId] = os.clock()
    end
end

function CombatService.isBlocking(characterId: string): boolean
    return playerBlocking[characterId] == true
end

function CombatService.getPendingAttack(characterId: string): PendingAttack?
    return pendingAttacks[characterId]
end

function CombatService.clearSyntheticState(characterId: string)
    clearCharacterRuntimeState(characterId)
end

local function initializeCharacterState(player: Player, character: Model)
    local characterId = character.Name
    local playerId = tostring(player.UserId)
    local weaponId = playerWeapons[player] or 'sword_basic'
    local classId = playerClasses[player] or 'vanguard'

    clearCharacterRuntimeState(characterId)
    StaminaSystem.getOrCreateState(characterId, playerId)
    LocomotionStateMachine.getOrCreateState(characterId, playerId)
    DodgeSystem.getOrCreateState(characterId, playerId)
    PostureSystem.getOrCreateState(characterId, playerId, weaponId, classId)
    PostureSystem.setCharacterClassId(characterId, classId)
    DodgeSystem.setCharacterClassId(characterId, classId)
    ActionGraph.getOrCreateState(characterId, playerId, weaponId)
end

Players.PlayerAdded:Connect(function(player)
    playerWeapons[player] = 'sword_basic'
    playerClasses[player] = 'vanguard'
    player.CharacterRemoving:Connect(function(character)
        clearCharacterRuntimeState(character.Name)
    end)
    player.CharacterAdded:Connect(function(character)
        initializeCharacterState(player, character)
    end)
    if player.Character then
        initializeCharacterState(player, player.Character)
    end
end)

function CombatService.setPlayerWeapon(player: Player, weaponId: string): boolean
    local classId = playerClasses[player] or 'vanguard'
    local weapon = WeaponConfig[weaponId]
    if not weapon then
        return false
    end
    local archetype = weapon.archetype
    if not MoveAccessRules.canUseWeaponArchetype(classId, archetype) then
        return false
    end
    playerWeapons[player] = weaponId
    local character = player.Character
    if character then
        local characterId = character.Name
        PostureSystem.setCharacterClassId(characterId, classId)
        DodgeSystem.setCharacterClassId(characterId, classId)
    end
    return true
end

function CombatService.setPlayerClass(player: Player, classId: string)
    playerClasses[player] = classId
    local character = player.Character
    if character then
        local characterId = character.Name
        PostureSystem.setCharacterClassId(characterId, classId)
        DodgeSystem.setCharacterClassId(characterId, classId)
        local doctrine = ClassDoctrine.get(classId)
        TelemetryService.emit('class_doctrine_set', {
            playerId = tostring(player.UserId),
            characterId = characterId,
            classId = classId,
            doctrineTags = if doctrine then doctrine.doctrineTags else {},
        })
    end
end

function CombatService.getPlayerClass(player: Player): string
    return playerClasses[player] or 'vanguard'
end

if Players then
    Players.PlayerRemoving:Connect(function(player)
        local characterId = getCharacterId(player)
        playerWeapons[player] = nil
        if characterId then
            clearCharacterRuntimeState(characterId)
        end
    end)
end

return CombatService
