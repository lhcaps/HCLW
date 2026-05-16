--[[
    MovementController - client bridge for authoritative locomotion updates.
    Keeps local movement feel responsive while syncing movement state/debug data
    from MovementService.
]]

local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local UserInputService = game:GetService('UserInputService')
local Workspace = game:GetService('Workspace')

local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)
local MovementTypes = require(script.Parent.Parent.Parent.Shared.Types.MovementTypes)
local MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)
local InputConfig = require(script.Parent.Parent.Parent.Shared.Config.InputConfig)

export type LocomotionState = MovementTypes.LocomotionState
export type DodgeState = MovementTypes.DodgeState
export type LocomotionInput = MovementTypes.LocomotionInput
export type LocomotionUpdate = MovementTypes.LocomotionUpdate

type DebugInfo = {
    movementState: string,
    isGrounded: boolean,
    combatLockActive: boolean,
    combatState: string?,
    state: LocomotionState,
    stamina: number,
    maxStamina: number,
    staminaPercent: number,
    tempo: number,
    maxTempo: number,
    tempoPercent: number,
    dodgeState: DodgeState,
    cooldownRemaining: number,
    isSprinting: boolean,
    isStrafeLocked: boolean,
    isCrouching: boolean,
    isHidden: boolean,
    isCombatTagged: boolean,
    traversalLocked: boolean,
    combatTagSecondsRemaining: number,
    lastRejectedReason: string?,
    lastUpdateAccepted: boolean,
    traversalReason: string?,
    shiftLockEnabled: boolean,
    moveDirection: Vector3,
    horizontalSpeed: number,
    verticalSpeed: number,
}

local MovementController = {}

local localPlayer = Players.LocalPlayer
local initialized = false
local nextSequenceNumber = 1

local inputState = {
    sprintHeld = false,
    crouchHeld = false,
    walkActive = false,
    crouchMode = 'none',
    shiftLockEnabled = false,
}

local predictedState: LocomotionState = 'idle'
local predictedStamina = 100
local predictedMaxStamina = 100
local predictedStaminaPercent = 1
local predictedTempo = 0
local predictedMaxTempo = 100
local predictedTempoPercent = 0
local predictedIsSprinting = false
local predictedIsStrafeLocked = false
local predictedIsCrouching = false
local predictedIsHidden = false
local predictedDodgeState: DodgeState = 'idle'
local predictedCooldownRemaining = 0
local predictedIsCombatTagged = false
local predictedTraversalLocked = false
local predictedCombatTagSecondsRemaining = 0
local predictedLastRejectedReason: string? = nil
local predictedLastUpdateAccepted = true
local predictedTraversalReason: string? = nil

local lastMovementDirection = Vector3.new(0, 0, -1)
local lastKnownGrounded = true

local function getHorizontalVelocity(root: BasePart?): Vector3
    if not root then
        return Vector3.zero
    end

    local velocity = root.AssemblyLinearVelocity
    return Vector3.new(velocity.X, 0, velocity.Z)
end

local function getCharacter(): Model?
    return localPlayer.Character
end

local function getRootPart(character: Model?): BasePart?
    if not character then
        return nil
    end

    local root = character:FindFirstChild('HumanoidRootPart')
    if root and root:IsA('BasePart') then
        return root
    end

    return character.PrimaryPart or character:FindFirstChildWhichIsA('BasePart')
end

local function getHumanoid(character: Model?): Humanoid?
    if not character then
        return nil
    end

    return character:FindFirstChildOfClass('Humanoid')
end

local function getLocalCharacterId(): string?
    local character = getCharacter()
    if not character then
        return nil
    end

    return character.Name
end

local function getMovementDirection(): Vector3
    local moveVector = Vector3.zero

    if UserInputService:IsKeyDown(InputConfig.movement.forward) then
        moveVector += Vector3.new(0, 0, -1)
    end
    if UserInputService:IsKeyDown(InputConfig.movement.backward) then
        moveVector += Vector3.new(0, 0, 1)
    end
    if UserInputService:IsKeyDown(InputConfig.movement.left) then
        moveVector += Vector3.new(-1, 0, 0)
    end
    if UserInputService:IsKeyDown(InputConfig.movement.right) then
        moveVector += Vector3.new(1, 0, 0)
    end

    local camera = Workspace.CurrentCamera
    if camera and moveVector.Magnitude > 0 then
        local world = camera.CFrame:VectorToWorldSpace(moveVector)
        moveVector = Vector3.new(world.X, 0, world.Z)
    end

    if moveVector.Magnitude > 0 then
        moveVector = moveVector.Unit
        lastMovementDirection = moveVector
    end

    return moveVector
end

local function sendInput(inputType: MovementTypes.LocomotionInputType, movementDirection: Vector3?)
    local character = getCharacter()
    if not character then
        return
    end

    local payload: LocomotionInput = {
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = nextSequenceNumber,
        clientTimestamp = os.clock() * 1000,
        inputType = inputType,
        movementDirection = movementDirection,
    }

    nextSequenceNumber += 1
    RemoteRegistry.getRemoteEvent('LOCOMOTION_INPUT'):FireServer(payload)
end

local function applyWalkSpeed()
    local humanoid = getHumanoid(getCharacter())
    if not humanoid then
        return
    end

    if predictedState == 'sprint' and predictedStaminaPercent > 0 then
        humanoid.WalkSpeed = MovementConfig.sprintSpeed
    elseif predictedState == 'strafe' then
        humanoid.WalkSpeed = MovementConfig.strafeSpeed
    elseif predictedState == 'crouch' then
        humanoid.WalkSpeed = MovementConfig.crouchSpeed
    elseif
        predictedState == 'jumpSquat'
        or predictedState == 'airDash'
        or predictedState == 'slide'
        or predictedState == 'landRecovery'
        or predictedState == 'stunned'
    then
        humanoid.WalkSpeed = 0
    else
        humanoid.WalkSpeed = MovementConfig.walkSpeed
    end
end

local function isShiftLockKey(input: InputObject): boolean
    return table.find(InputConfig.movement.shiftLock, input.KeyCode) ~= nil
end

local function applyShiftLockState()
    local humanoid = getHumanoid(getCharacter())
    if inputState.shiftLockEnabled then
        UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
        UserInputService.MouseIconEnabled = false
        if humanoid then
            humanoid.AutoRotate = false
        end
        return
    end

    if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
        UserInputService.MouseBehavior = Enum.MouseBehavior.Default
    end
    UserInputService.MouseIconEnabled = true
    if humanoid then
        humanoid.AutoRotate = true
    end
end

local function toggleShiftLock()
    inputState.shiftLockEnabled = not inputState.shiftLockEnabled
    applyShiftLockState()
end

local function shouldStartSlide(direction: Vector3): boolean
    if direction.Magnitude <= 0.05 then
        return false
    end

    return predictedState == 'sprint' or inputState.sprintHeld
end

local function alignCharacterToCamera()
    if not inputState.shiftLockEnabled then
        return
    end

    if predictedState == 'slide' or predictedState == 'airDash' then
        return
    end

    local character = getCharacter()
    local root = getRootPart(character)
    local camera = Workspace.CurrentCamera
    if not root or not camera then
        return
    end

    local lookVector = Vector3.new(camera.CFrame.LookVector.X, 0, camera.CFrame.LookVector.Z)
    if lookVector.Magnitude <= 0 then
        return
    end

    root.CFrame = CFrame.lookAt(root.Position, root.Position + lookVector.Unit)
end

local function onServerUpdate(update: LocomotionUpdate)
    predictedState = update.state
    predictedStamina = update.stamina
    predictedMaxStamina = update.maxStamina
    predictedStaminaPercent = update.staminaPercent
    predictedTempo = update.tempo or predictedTempo
    predictedMaxTempo = update.maxTempo or predictedMaxTempo
    predictedTempoPercent = update.tempoPercent or predictedTempoPercent
    predictedIsSprinting = update.isSprinting
    predictedIsStrafeLocked = update.isStrafeLocked
    predictedIsCrouching = update.isCrouching == true
    predictedIsHidden = update.isHidden == true
    predictedDodgeState = update.dodgeState
    predictedCooldownRemaining = update.cooldownRemaining
    predictedIsCombatTagged = update.isCombatTagged == true
    predictedTraversalLocked = update.traversalLocked == true
    predictedCombatTagSecondsRemaining = update.combatTagSecondsRemaining or 0
    predictedLastRejectedReason = update.rejectedReason
    predictedLastUpdateAccepted = update.accepted == true
    predictedTraversalReason = update.traversalReason

    if not update.accepted and update.rejectedReason == 'sprint_guard_failed' then
        inputState.sprintHeld = false
    end

    applyWalkSpeed()
end

local function shouldConsiderAirborne(humanoid: Humanoid?): boolean
    return humanoid ~= nil and humanoid.FloorMaterial == Enum.Material.Air
end

local function updateMovementSignals()
    local character = getCharacter()
    local humanoid = getHumanoid(character)
    if not humanoid then
        inputState.walkActive = false
        lastKnownGrounded = true
        return
    end

    local moveDirection = getMovementDirection()
    local moving = moveDirection.Magnitude > 0.05
    local airborne = shouldConsiderAirborne(humanoid)

    if moving and not airborne and not inputState.walkActive then
        sendInput('walk_on', moveDirection)
        inputState.walkActive = true
    elseif (not moving or airborne) and inputState.walkActive then
        sendInput('walk_off', nil)
        inputState.walkActive = false
    end

    if airborne ~= (not lastKnownGrounded) then
        if airborne then
            sendInput('airborne', moveDirection)
        else
            sendInput('landed', nil)
        end
    end

    lastKnownGrounded = not airborne
    applyWalkSpeed()
end

local function startInputListening()
    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then
            return
        end

        if isShiftLockKey(input) then
            toggleShiftLock()
            return
        end

        if input.KeyCode == InputConfig.movement.sprint then
            inputState.sprintHeld = true
            sendInput('sprint_on', getMovementDirection())
            return
        end

        if table.find(InputConfig.movement.crouch, input.KeyCode) then
            inputState.crouchHeld = true
            local moveDirection = getMovementDirection()
            if shouldStartSlide(moveDirection) then
                inputState.crouchMode = 'slide'
                sendInput('slide', moveDirection)
            else
                inputState.crouchMode = 'crouch'
                sendInput('crouch_on', moveDirection)
            end
            return
        end

        if input.KeyCode == InputConfig.movement.jump then
            sendInput('jump', getMovementDirection())
        end
    end)

    UserInputService.InputEnded:Connect(function(input, _gameProcessed)
        if input.KeyCode == InputConfig.movement.sprint then
            inputState.sprintHeld = false
            sendInput('sprint_off', nil)
            return
        end

        if table.find(InputConfig.movement.crouch, input.KeyCode) then
            inputState.crouchHeld = false
            if inputState.crouchMode == 'crouch' then
                sendInput('crouch_off', nil)
            end
            inputState.crouchMode = 'none'
        end
    end)
end

function MovementController.init()
    if initialized then
        return
    end
    initialized = true

    RemoteRegistry.getRemoteEvent('LOCOMOTION_UPDATE').OnClientEvent:Connect(onServerUpdate)
    startInputListening()

    RunService.RenderStepped:Connect(function()
        updateMovementSignals()
        alignCharacterToCamera()
        applyShiftLockState()
    end)
end

function MovementController.getMovementDirection(): Vector3
    return getMovementDirection()
end

function MovementController.getLastDirection(): Vector3
    if lastMovementDirection.Magnitude > 0 then
        return lastMovementDirection.Unit
    end

    return Vector3.new(0, 0, -1)
end

function MovementController.isAirborneLike(): boolean
    if
        predictedState == 'jumpSquat'
        or predictedState == 'airborne'
        or predictedState == 'airDash'
    then
        return true
    end

    return shouldConsiderAirborne(getHumanoid(getCharacter()))
end

function MovementController.sendAirDash(direction: Vector3?)
    sendInput('air_dash', direction or getMovementDirection())
end

function MovementController.applyLocalDownslamVelocity(direction: Vector3?)
    local root = getRootPart(getCharacter())
    if not root then
        return
    end

    local launchDirection = direction
    if not launchDirection or launchDirection.Magnitude <= 0 then
        launchDirection = MovementController.getLastDirection()
    end

    local flattened = Vector3.new(launchDirection.X, 0, launchDirection.Z)
    if flattened.Magnitude <= 0 then
        flattened = Vector3.new(0, 0, -1)
    else
        flattened = flattened.Unit
    end

    root.AssemblyLinearVelocity = Vector3.new(
        flattened.X * (MovementConfig.airDash.speed * 0.55),
        -MovementConfig.slide.jumpVerticalVelocity,
        flattened.Z * (MovementConfig.airDash.speed * 0.55)
    )
end

function MovementController.getCurrentState(): LocomotionState
    return predictedState
end

function MovementController.getDebugInfo(_characterId: string?): DebugInfo
    local root = getRootPart(getCharacter())
    local moveDirection = getMovementDirection()
    local horizontalVelocity = getHorizontalVelocity(root)
    local verticalSpeed = if root then root.AssemblyLinearVelocity.Y else 0

    return {
        movementState = string.upper(predictedState),
        isGrounded = not MovementController.isAirborneLike(),
        combatLockActive = predictedTraversalLocked,
        combatState = nil,
        state = predictedState,
        stamina = predictedStamina,
        maxStamina = predictedMaxStamina,
        staminaPercent = predictedStaminaPercent,
        tempo = predictedTempo,
        maxTempo = predictedMaxTempo,
        tempoPercent = predictedTempoPercent,
        dodgeState = predictedDodgeState,
        cooldownRemaining = predictedCooldownRemaining,
        isSprinting = predictedIsSprinting,
        isStrafeLocked = predictedIsStrafeLocked,
        isCrouching = predictedIsCrouching,
        isHidden = predictedIsHidden,
        isCombatTagged = predictedIsCombatTagged,
        traversalLocked = predictedTraversalLocked,
        combatTagSecondsRemaining = predictedCombatTagSecondsRemaining,
        lastRejectedReason = predictedLastRejectedReason,
        lastUpdateAccepted = predictedLastUpdateAccepted,
        traversalReason = predictedTraversalReason,
        shiftLockEnabled = inputState.shiftLockEnabled,
        moveDirection = moveDirection,
        horizontalSpeed = horizontalVelocity.Magnitude,
        verticalSpeed = verticalSpeed,
    }
end

function MovementController.getLocalCharacterId(): string?
    return getLocalCharacterId()
end

function MovementController.isShiftLockEnabled(): boolean
    return inputState.shiftLockEnabled
end

return MovementController
