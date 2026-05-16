--[[
    MovementService - authoritative grounded locomotion, dodge bridge, and traversal governance.
]]

local Players = if game then game:GetService('Players') else nil
local RunService = if game then game:GetService('RunService') else nil

local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)
local MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)
local MovementTypes = require(script.Parent.Parent.Parent.Shared.Types.MovementTypes)
local CombatConfig = require(script.Parent.Parent.Parent.Shared.Config.CombatConfig)

local AntiAbuseService = require(script.Parent.AntiAbuseService)
local TelemetryService = require(script.Parent.TelemetryService)
local CombatTagService = require(script.Parent.Parent.Combat.CombatTagService)
local LocomotionStateMachine = require(script.Parent.Parent.Movement.LocomotionStateMachine)
local DodgeSystem = require(script.Parent.Parent.Movement.DodgeSystem)
local StaminaSystem = require(script.Parent.Parent.Systems.StaminaSystem)

local MovementService = {}

local initialized = false
local inputConnection: RBXScriptConnection? = nil
local updateConnection: RBXScriptConnection? = nil
local lastBroadcastTime = 0
local BROADCAST_INTERVAL = 0.1
local INPUT_TIMEOUT_MS = 1500

local playerSequence: { [Player]: number } = {}

local function getCharacterRootPart(character: Model?): BasePart?
    if not character then
        return nil
    end

    local root = character:FindFirstChild('HumanoidRootPart')
    if root and root:IsA('BasePart') then
        return root
    end

    return character.PrimaryPart or character:FindFirstChildWhichIsA('BasePart')
end

local function resolveLaunchDirection(rawDirection: Vector3?, fallbackDirection: Vector3?): Vector3
    if rawDirection and rawDirection.Magnitude > 0 then
        local flattened = Vector3.new(rawDirection.X, 0, rawDirection.Z)
        if flattened.Magnitude > 0 then
            return flattened.Unit
        end
    end
    if fallbackDirection and fallbackDirection.Magnitude > 0 then
        local flattened = Vector3.new(fallbackDirection.X, 0, fallbackDirection.Z)
        if flattened.Magnitude > 0 then
            return flattened.Unit
        end
    end
    return Vector3.new(0, 0, -1)
end

local function getHorizontalSpeed(velocity: Vector3): number
    return Vector3.new(velocity.X, 0, velocity.Z).Magnitude
end

local function applySlideVelocity(character: Model?, direction: Vector3?)
    local root = getCharacterRootPart(character)
    if not root then
        return
    end

    local launchDirection = resolveLaunchDirection(direction, root.CFrame.LookVector)
    local currentVelocity = root.AssemblyLinearVelocity
    local launchSpeed = math.max(
        MovementConfig.slide.launchVelocity,
        getHorizontalSpeed(currentVelocity) * MovementConfig.slide.momentumCarry
    )
    root.AssemblyLinearVelocity = Vector3.new(
        launchDirection.X * launchSpeed,
        currentVelocity.Y,
        launchDirection.Z * launchSpeed
    )
end

local function applyAirDashVelocity(character: Model?, direction: Vector3?)
    local root = getCharacterRootPart(character)
    if not root then
        return
    end

    local launchDirection = resolveLaunchDirection(direction, root.CFrame.LookVector)
    local currentVelocity = root.AssemblyLinearVelocity
    local launchSpeed = math.max(
        MovementConfig.airDash.speed,
        getHorizontalSpeed(currentVelocity) * MovementConfig.airDash.momentumCarry
    )
    root.AssemblyLinearVelocity = Vector3.new(
        launchDirection.X * launchSpeed,
        currentVelocity.Y,
        launchDirection.Z * launchSpeed
    )
end

local function applySlideJumpVelocity(character: Model?, direction: Vector3?)
    local root = getCharacterRootPart(character)
    if not root then
        return
    end

    local launchDirection = resolveLaunchDirection(direction, root.CFrame.LookVector)
    local currentVelocity = root.AssemblyLinearVelocity
    local launchSpeed = math.max(
        MovementConfig.slide.jumpForwardVelocity,
        getHorizontalSpeed(currentVelocity) * MovementConfig.slide.jumpMomentumCarry
    )
    root.AssemblyLinearVelocity = Vector3.new(
        launchDirection.X * launchSpeed,
        MovementConfig.slide.jumpVerticalVelocity,
        launchDirection.Z * launchSpeed
    )
end

local function buildSprintMap(): { [string]: boolean }
    local sprinting: { [string]: boolean } = {}
    for characterId, state in pairs(LocomotionStateMachine.getAllStates()) do
        sprinting[characterId] = state.isSprinting
    end
    return sprinting
end

local function buildUpdate(
    player: Player,
    sequenceNumber: number,
    serverTimestamp: number,
    accepted: boolean,
    rejectedReason: MovementTypes.MovementRejectionReason?,
    traversalReason: string?
): MovementTypes.LocomotionUpdate?
    local character = player.Character
    if not character then
        return nil
    end

    local characterId = character.Name
    local locomotionState = LocomotionStateMachine.getState(characterId)
    local dodgeState = DodgeSystem.getState(characterId)
    local tagHud = CombatTagService.getHudState(characterId)

    local cooldownRemaining = 0
    if dodgeState then
        cooldownRemaining = math.max(0, dodgeState.cooldownEndTime - os.clock())
    end

    return {
        sequenceNumber = sequenceNumber,
        serverTimestamp = serverTimestamp,
        accepted = accepted,
        rejectedReason = rejectedReason,
        state = locomotionState and locomotionState.state or 'idle',
        stamina = StaminaSystem.getStamina(characterId),
        maxStamina = CombatConfig.stamina.maxStamina,
        staminaPercent = StaminaSystem.getStaminaPercent(characterId),
        isSprinting = locomotionState and locomotionState.isSprinting or false,
        isStrafeLocked = locomotionState and locomotionState.isStrafeLocked or false,
        isCrouching = locomotionState and locomotionState.isCrouching or false,
        isHidden = locomotionState and locomotionState.isHidden or false,
        tempo = StaminaSystem.getTempo(characterId),
        maxTempo = CombatConfig.tempo.maxTempo,
        tempoPercent = StaminaSystem.getTempoPercent(characterId),
        dodgeState = dodgeState and dodgeState.state or 'idle',
        cooldownRemaining = cooldownRemaining,
        isCombatTagged = tagHud.isTagged,
        combatTagSecondsRemaining = tagHud.secondsRemaining,
        trackedOpponents = tagHud.trackedOpponents,
        traversalLocked = tagHud.traversalLocked,
        traversalReason = traversalReason,
    }
end

function MovementService.init()
    if initialized then
        return
    end
    initialized = true

    RemoteRegistry.initialize()

    local inputRemote = RemoteRegistry.getRemoteEvent('LOCOMOTION_INPUT')
    if inputConnection then
        inputConnection:Disconnect()
    end
    inputConnection = inputRemote.OnServerEvent:Connect(function(player, payload)
        MovementService.onLocomotionInput(player, payload)
    end)

    MovementService.startServerTick()
    TelemetryService.emit('movement_service_initialized', {})
end

function MovementService.startServerTick()
    if not RunService then
        return
    end

    if updateConnection then
        updateConnection:Disconnect()
    end

    local lastTick = os.clock()
    updateConnection = RunService.Heartbeat:Connect(function()
        local now = os.clock()
        local deltaTime = now - lastTick
        lastTick = now

        DodgeSystem.update(now)
        LocomotionStateMachine.update(now, deltaTime)
        StaminaSystem.update(deltaTime, buildSprintMap())
        MovementService.broadcastUpdates()
    end)
end

function MovementService.onLocomotionInput(player: Player, payload: any)
    if type(payload) ~= 'table' then
        return
    end

    local character = player.Character
    if not character then
        return
    end

    local characterId = character.Name
    local playerId = tostring(player.UserId)
    local inputType = payload.inputType
    if not inputType then
        return
    end

    local nowMs = os.clock() * 1000
    local abuseOkay, abuseReason, isAnomaly = AntiAbuseService.check('movement', playerId, nowMs)
    if not abuseOkay then
        TelemetryService.emit('movement_rate_limited', {
            playerId = playerId,
            reason = abuseReason,
            isAnomaly = isAnomaly,
            anomalyScore = AntiAbuseService.getAnomalyScore(playerId),
        })
        AntiAbuseService.recordRejection(
            playerId,
            'movement',
            abuseReason or 'rate_limited',
            'medium'
        )
        return
    end

    if payload.clientTimestamp and nowMs - payload.clientTimestamp > INPUT_TIMEOUT_MS then
        TelemetryService.emit('movement_input_timeout', {
            playerId = playerId,
        })
        return
    end

    playerSequence[player] = (playerSequence[player] or 0) + 1
    LocomotionStateMachine.getOrCreateState(characterId, playerId)
    DodgeSystem.getOrCreateState(characterId, playerId)
    local sequenceNumber = playerSequence[player]

    local accepted = false
    local rejectedReason: MovementTypes.MovementRejectionReason? = nil
    local traversalReason: string? = nil

    if inputType == 'walk_on' then
        local result = LocomotionStateMachine.tryWalk(characterId, playerId)
        accepted = result.valid
        rejectedReason = result.reason
    elseif inputType == 'walk_off' then
        LocomotionStateMachine.forceTransition(characterId, 'idle', 'walk_off')
        accepted = true
    elseif inputType == 'sprint_on' then
        local result = LocomotionStateMachine.trySprint(characterId, playerId)
        accepted = result.valid
        rejectedReason = result.reason
    elseif inputType == 'sprint_off' then
        local result = LocomotionStateMachine.stopSprint(characterId)
        accepted = result.valid
        rejectedReason = result.reason
    elseif inputType == 'strafe_on' then
        local result =
            LocomotionStateMachine.tryStrafe(characterId, playerId, payload.movementDirection)
        accepted = result.valid
        rejectedReason = result.reason
    elseif inputType == 'strafe_off' then
        local result = LocomotionStateMachine.exitStrafe(characterId)
        accepted = result.valid
        rejectedReason = result.reason
    elseif inputType == 'crouch_on' then
        local result =
            LocomotionStateMachine.tryCrouch(characterId, playerId, payload.movementDirection)
        accepted = result.valid
        rejectedReason = result.reason
    elseif inputType == 'crouch_off' then
        local result = LocomotionStateMachine.exitCrouch(characterId)
        accepted = result.valid
        rejectedReason = result.reason
    elseif inputType == 'jump' then
        local currentState = LocomotionStateMachine.getCurrentState(characterId)
        local result = if currentState == 'slide'
            then LocomotionStateMachine.trySlideJump(
                characterId,
                playerId,
                payload.movementDirection
            )
            else LocomotionStateMachine.tryJumpSquat(characterId, playerId)
        accepted = result.valid
        rejectedReason = result.reason
        if accepted then
            if currentState == 'slide' then
                local locomotionState = LocomotionStateMachine.getState(characterId)
                applySlideJumpVelocity(
                    character,
                    locomotionState and locomotionState.slideDirection or payload.movementDirection
                )
            end
        end
    elseif inputType == 'airborne' then
        local result = LocomotionStateMachine.markAirborne(characterId)
        accepted = result.valid
        rejectedReason = result.reason
    elseif inputType == 'air_dash' then
        if not StaminaSystem.consumeStamina(characterId, MovementConfig.airDash.staminaCost) then
            accepted = false
            rejectedReason = 'insufficient_stamina'
        else
            local result =
                LocomotionStateMachine.tryAirDash(characterId, playerId, payload.movementDirection)
            accepted = result.valid
            rejectedReason = result.reason
            if accepted then
                local locomotionState = LocomotionStateMachine.getState(characterId)
                applyAirDashVelocity(
                    character,
                    locomotionState and locomotionState.airDashDirection
                        or payload.movementDirection
                )
                StaminaSystem.addTempo(characterId, CombatConfig.tempo.movementGain + 2)
            else
                StaminaSystem.restoreStamina(characterId, MovementConfig.airDash.staminaCost)
            end
        end
    elseif inputType == 'landed' then
        local result = LocomotionStateMachine.markLanded(characterId)
        accepted = result.valid
        rejectedReason = result.reason
    elseif inputType == 'slide' then
        local result = LocomotionStateMachine.trySlideWithDirection(
            characterId,
            playerId,
            payload.movementDirection
        )
        accepted = result.valid
        rejectedReason = result.reason
        if accepted then
            local locomotionState = LocomotionStateMachine.getState(characterId)
            applySlideVelocity(
                character,
                locomotionState and locomotionState.slideDirection or payload.movementDirection
            )
            StaminaSystem.addTempo(characterId, CombatConfig.tempo.movementGain)
        end
    elseif inputType == 'traversal_parkour' or inputType == 'traversal_glide' then
        local traversalType: MovementTypes.TraversalType = if inputType == 'traversal_glide'
            then 'glide'
            else 'parkour'
        local decision = CombatTagService.canDeployTraversal(characterId, traversalType)
        accepted = decision.allowed
        traversalReason = decision.reason
        rejectedReason = decision.reason :: any
        TelemetryService.emit('movement_traversal_attempt', {
            characterId = characterId,
            traversalType = traversalType,
            allowed = decision.allowed,
            reason = decision.reason,
            penaltyMultiplier = decision.penaltyMultiplier,
        })
    end

    local update =
        buildUpdate(player, sequenceNumber, nowMs, accepted, rejectedReason, traversalReason)
    if update then
        RemoteRegistry.getRemoteEvent('LOCOMOTION_UPDATE'):FireClient(player, update)
    end
end

function MovementService.broadcastUpdates()
    local nowSeconds = os.clock()
    if nowSeconds - lastBroadcastTime < BROADCAST_INTERVAL then
        return
    end
    lastBroadcastTime = nowSeconds

    local updateRemote = RemoteRegistry.getRemoteEvent('LOCOMOTION_UPDATE')
    local nowMs = nowSeconds * 1000

    if not Players then
        return
    end

    for _, player in ipairs(Players:GetPlayers()) do
        local update = buildUpdate(player, playerSequence[player] or 0, nowMs, true, nil, nil)
        if update then
            updateRemote:FireClient(player, update)
        end
    end
end

function MovementService.getDebugInfo(player: Player): { [string]: any }?
    local character = player.Character
    if not character then
        return nil
    end

    local characterId = character.Name
    return {
        locomotion = LocomotionStateMachine.getDebugInfo(characterId),
        dodge = DodgeSystem.getDebugInfo(characterId),
        stamina = StaminaSystem.getStamina(characterId),
        combatTag = CombatTagService.getHudState(characterId),
    }
end

if Players then
    Players.PlayerRemoving:Connect(function(player)
        playerSequence[player] = nil
    end)
end

return MovementService
