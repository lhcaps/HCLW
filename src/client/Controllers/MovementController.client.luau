--[[
    MovementController - Client-side movement input and state prediction.
    Sends locomotion inputs (sprint on/off, strafe) to server via LOCOMOTION_INPUT.
    Receives LOCOMOTION_UPDATE from server to update local predicted state.
    Server is authoritative; client only predicts feel.
]]

local Players = game:GetService('Players')
local UserInputService = game:GetService('UserInputService')
local RunService = game:GetService('RunService')

local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)
local MovementTypes = require(script.Parent.Parent.Parent.Shared.Types.MovementTypes)
local MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)

local MovementController = {}

-- Local state
local localPlayer = Players.LocalPlayer
local nextSequenceNumber = 1

-- Predicted locomotion state (synced from server, predicted locally)
local predictedState: MovementTypes.LocomotionState = 'idle'
local predictedStamina: number = 100
local predictedMaxStamina: number = 100
local predictedStaminaPercent: number = 1
local predictedIsSprinting: boolean = false
local predictedIsStrafeLocked: boolean = false
local predictedDodgeState: string = 'idle'
local predictedCooldownRemaining: number = 0

-- Input state
local isSprintHeld = false
local isStrafeHeld = false
local lastMovementDirection = Vector3.new(0, 0, 0)
local isInputEnabled = true

-- UI / feedback state
local isDebugVisible = false

function MovementController.init()
    -- Listen for state updates from server
    local updateRemote = RemoteRegistry.getRemoteEvent('LOCOMOTION_UPDATE')
    updateRemote.OnClientEvent:Connect(function(update: MovementTypes.LocomotionUpdate)
        MovementController.onServerUpdate(update)
    end)

    -- Set up keyboard input listeners
    MovementController.setupInputListeners()

    -- Start client prediction loop
    MovementController.startPredictionLoop()

    print('[MovementController] Initialized')
end

-- Set up keyboard input listeners
function MovementController.setupInputListeners()
    -- Sprint: Left Shift
    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then
            return
        end
        if not isInputEnabled then
            return
        end

        if input.KeyCode == Enum.KeyCode.LeftShift then
            isSprintHeld = true
            MovementController.sendSprintOn()
        elseif input.KeyCode == Enum.KeyCode.G then
            -- Toggle debug panel (placeholder - actual panel is separate)
            isDebugVisible = not isDebugVisible
        end
    end)

    UserInputService.InputEnded:Connect(function(input: InputObject, _: InputObject)
        if input.KeyCode == Enum.KeyCode.LeftShift then
            isSprintHeld = false
            MovementController.sendSprintOff()
        end
    end)

    -- Block/Strafe: Right Mouse Button
    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then
            return
        end
        if not isInputEnabled then
            return
        end

        if input.KeyCode == Enum.KeyCode.RightControl then
            isStrafeHeld = true
            local direction = MovementController.getMovementDirection()
            MovementController.sendStrafeOn(direction)
        end
    end)

    UserInputService.InputEnded:Connect(function(input: InputObject, _: InputObject)
        if input.KeyCode == Enum.KeyCode.RightControl then
            isStrafeHeld = false
            MovementController.sendStrafeOff()
        end
    end)
end

-- Client prediction loop
function MovementController.startPredictionLoop()
    RunService.RenderStepped:Connect(function()
        MovementController.updatePrediction()
    end)
end

-- Update local prediction based on input state
function MovementController.updatePrediction()
    local character = localPlayer.Character
    if not character then
        return
    end

    local humanoid = character:FindFirstChildOfClass('Humanoid')
    if not humanoid then
        return
    end

    -- Update movement direction cache
    local moveDir = MovementController.getMovementDirection()
    if moveDir.Magnitude > 0 then
        lastMovementDirection = moveDir
    end

    -- Set WalkSpeed based on predicted state (server sets this too, but
    -- client needs it for feel. Server remains authoritative for gameplay truth.)
    if predictedState == 'sprint' and predictedStaminaPercent > 0 then
        humanoid.WalkSpeed = MovementConfig.sprintSpeed
    elseif
        predictedState == 'strafe'
        or predictedState == 'dodgeRecovery'
        or predictedState == 'landRecovery'
    then
        humanoid.WalkSpeed = MovementConfig.strafeSpeed
    elseif
        predictedState == 'dodgeStartup'
        or predictedState == 'dodgeIFrame'
        or predictedState == 'dodgeTravel'
        or predictedState == 'stunned'
    then
        humanoid.WalkSpeed = 0
    else
        humanoid.WalkSpeed = MovementConfig.walkSpeed
    end

    -- Visual feedback: FOV for sprint
    if predictedState == 'sprint' then
        local camera = workspace.CurrentCamera
        if camera then
            -- Subtle FOV increase for sprint feel (0.5 degree boost)
            local currentFOV = camera.FieldOfView
            if currentFOV < 72 then
                camera.FieldOfView = 71
            end
        end
    end
end

-- Get camera-relative movement direction
function MovementController.getMovementDirection(): Vector3
    local moveVector = Vector3.new(0, 0, 0)

    if UserInputService:IsKeyDown(Enum.KeyCode.W) then
        moveVector.Z -= 1
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.S) then
        moveVector.Z += 1
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.A) then
        moveVector.X -= 1
    end
    if UserInputService:IsKeyDown(Enum.KeyCode.D) then
        moveVector.X += 1
    end

    local camera = workspace.CurrentCamera
    if camera then
        moveVector = camera.CFrame:VectorToWorldSpace(moveVector)
        moveVector = Vector3.new(moveVector.X, 0, moveVector.Z)
        if moveVector.Magnitude > 0 then
            moveVector = moveVector.Unit
        end
    end

    return moveVector
end

-- Get last movement direction
function MovementController.getLastDirection(): Vector3
    if lastMovementDirection.Magnitude > 0 then
        return lastMovementDirection.Unit
    end
    return Vector3.new(0, 0, -1)
end

-- Send sprint on
function MovementController.sendSprintOn()
    if not isInputEnabled then
        return
    end

    local character = localPlayer.Character
    if not character then
        return
    end

    local seq = nextSequenceNumber
    nextSequenceNumber += 1

    local payload = {
        inputType = 'sprint_on',
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = seq,
        clientTimestamp = os.clock() * 1000,
        movementDirection = MovementController.getMovementDirection(),
    }

    local remote = RemoteRegistry.getRemoteEvent('LOCOMOTION_INPUT')
    remote:FireServer(payload)
end

-- Send sprint off
function MovementController.sendSprintOff()
    if not isInputEnabled then
        return
    end

    local character = localPlayer.Character
    if not character then
        return
    end

    local seq = nextSequenceNumber
    nextSequenceNumber += 1

    local payload = {
        inputType = 'sprint_off',
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = seq,
        clientTimestamp = os.clock() * 1000,
    }

    local remote = RemoteRegistry.getRemoteEvent('LOCOMOTION_INPUT')
    remote:FireServer(payload)
end

-- Send strafe on
function MovementController.sendStrafeOn(direction: Vector3)
    if not isInputEnabled then
        return
    end

    local character = localPlayer.Character
    if not character then
        return
    end

    local seq = nextSequenceNumber
    nextSequenceNumber += 1

    local payload = {
        inputType = 'strafe_on',
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = seq,
        clientTimestamp = os.clock() * 1000,
        movementDirection = direction,
    }

    local remote = RemoteRegistry.getRemoteEvent('LOCOMOTION_INPUT')
    remote:FireServer(payload)
end

-- Send strafe off
function MovementController.sendStrafeOff()
    if not isInputEnabled then
        return
    end

    local character = localPlayer.Character
    if not character then
        return
    end

    local seq = nextSequenceNumber
    nextSequenceNumber += 1

    local payload = {
        inputType = 'strafe_off',
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = seq,
        clientTimestamp = os.clock() * 1000,
    }

    local remote = RemoteRegistry.getRemoteEvent('LOCOMOTION_INPUT')
    remote:FireServer(payload)
end

-- Handle server state update (reconciliation)
function MovementController.onServerUpdate(update: MovementTypes.LocomotionUpdate)
    -- Update predicted state from server truth
    predictedState = update.state
    predictedStamina = update.stamina
    predictedMaxStamina = update.maxStamina
    predictedStaminaPercent = update.staminaPercent
    predictedIsSprinting = update.isSprinting
    predictedIsStrafeLocked = update.isStrafeLocked
    predictedDodgeState = update.dodgeState
    predictedCooldownRemaining = update.cooldownRemaining

    -- Sync input held state if server rejected sprint
    if not update.accepted and update.rejectedReason == 'sprint_guard_failed' then
        isSprintHeld = false
    end
end

-- Getters for debug panel
function MovementController.getCurrentState(): MovementTypes.LocomotionState
    return predictedState
end

function MovementController.getStaminaPercent(): number
    return predictedStaminaPercent
end

function MovementController.getStaminaInfo(): (number, number)
    return predictedStamina, predictedMaxStamina
end

function MovementController.getDodgeState(): string
    return predictedDodgeState
end

function MovementController.getCooldownRemaining(): number
    return predictedCooldownRemaining
end

function MovementController.getIsSprinting(): boolean
    return predictedIsSprinting
end

function MovementController.getDebugInfo(): { [string]: any }
    return {
        state = predictedState,
        stamina = predictedStamina,
        maxStamina = predictedMaxStamina,
        staminaPercent = predictedStaminaPercent,
        isSprinting = predictedIsSprinting,
        isStrafeLocked = predictedIsStrafeLocked,
        dodgeState = predictedDodgeState,
        cooldownRemaining = predictedCooldownRemaining,
        sprintHeld = isSprintHeld,
        strafeHeld = isStrafeHeld,
    }
end

function MovementController.setInputEnabled(enabled: boolean)
    isInputEnabled = enabled
end

return MovementController
