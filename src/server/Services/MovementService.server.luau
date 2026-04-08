--[[
    MovementService - Server authoritative movement system.
    Manages locomotion state machine, stamina drain for sprint,
    and broadcasts state updates to clients.
    Single tick driver for all movement-related state machines.
]]

local Players = game:GetService('Players')
local RunService = game:GetService('RunService')

local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)
local MovementTypes = require(script.Parent.Parent.Parent.Shared.Types.MovementTypes)
local MovementConfig = require(script.Parent.Parent.Parent.Shared.Config.MovementConfig)
local CombatConfig = require(script.Parent.Parent.Parent.Shared.Config.CombatConfig)

local LocomotionStateMachine = require(script.Parent.Parent.Systems.LocomotionStateMachine)
local DodgeStateMachine = require(script.Parent.Parent.Systems.DodgeStateMachine)
local StaminaSystem = require(script.Parent.Parent.Systems.StaminaSystem)

local MovementService = {}

-- Server tick connection
local _updateConnection: RBXScriptConnection? = nil
local _lastBroadcastTime = 0
local BROADCAST_INTERVAL = 0.1 -- Throttle: send update at most every 100ms

-- Next sequence number per player
local playerSequence: { [Player]: number } = {}

-- Rate limiting
local INPUT_TIMEOUT_MS = 1500

-- Initialize the service
function MovementService.init()
    RemoteRegistry.initialize()

    -- Set up input handler
    local inputRemote = RemoteRegistry.getRemoteEvent('LOCOMOTION_INPUT')
    inputRemote.OnServerEvent:Connect(function(player, payload)
        MovementService.onLocomotionInput(player, payload)
    end)

    -- Register dodge state machine callbacks to sync with locomotion
    DodgeStateMachine.onDodgeStart(function(characterId, dodgeType)
        LocomotionStateMachine.onDodgeStarted(characterId, 'startup')
    end)

    DodgeStateMachine.onIFrameStart(function(characterId)
        LocomotionStateMachine.onDodgeStarted(characterId, 'iframe')
    end)

    -- DodgeStateMachine drives travel/recovery internally, but we need to
    -- bridge the phase transitions into locomotion states. We use Heartbeat
    -- to keep them in sync.
    MovementService.startServerTick()

    print('[MovementService] Initialized')
end

-- Main server tick
function MovementService.startServerTick()
    local lastTick = os.clock()

    _updateConnection = RunService.Heartbeat:Connect(function()
        local now = os.clock()
        local deltaTime = now - lastTick
        lastTick = now

        -- Tick all movement state machines
        LocomotionStateMachine.update()

        -- Tick stamina with sprint drain for each character
        for characterId: string, locState in pairs(LocomotionStateMachine.getAllStates()) do
            StaminaSystem.update(deltaTime, locState and locState.isSprinting or false)
        end

        -- Sync dodge phases to locomotion
        MovementService.syncDodgePhases()

        -- Broadcast updates to clients
        MovementService.broadcastUpdates()
    end)
end

-- Sync dodge state machine phases to locomotion state machine
function MovementService.syncDodgePhases()
    -- DodgeStateMachine is already doing its own tick via CombatService.
    -- We only need to bridge the remaining phase transitions:
    -- travel and recovery phases need to propagate to LocomotionStateMachine.
    -- This is a no-op for now because DodgeStateMachine drives travel/recovery
    -- via its own update(). The onDodgeStarted bridge above handles startup/iframe.
end

-- Process locomotion input from client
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
    local seq = (playerSequence[player] or 0) + 1
    playerSequence[player] = seq

    local inputType = payload.inputType
    if not inputType then
        return
    end

    local now = os.clock() * 1000

    if inputType == 'sprint_on' then
        MovementService.handleSprintOn(player, characterId, seq, now)
    elseif inputType == 'sprint_off' then
        MovementService.handleSprintOff(player, characterId, seq, now)
    elseif inputType == 'strafe_on' then
        MovementService.handleStrafeOn(player, characterId, seq, now, payload.movementDirection)
    elseif inputType == 'strafe_off' then
        MovementService.handleStrafeOff(player, characterId, seq, now)
    end
end

function MovementService.handleSprintOn(
    player: Player,
    characterId: string,
    seq: number,
    serverTimestamp: number
)
    LocomotionStateMachine.getOrCreateState(characterId, tostring(player.UserId))
    local result = LocomotionStateMachine.trySprint(characterId)
    MovementService.sendUpdate(
        player,
        seq,
        serverTimestamp,
        result.valid,
        result.reason or nil,
        LocomotionStateMachine.getState(characterId)
    )
end

function MovementService.handleSprintOff(
    player: Player,
    characterId: string,
    seq: number,
    serverTimestamp: number
)
    LocomotionStateMachine.getOrCreateState(characterId, tostring(player.UserId))
    local result = LocomotionStateMachine.stopSprint(characterId)
    MovementService.sendUpdate(
        player,
        seq,
        serverTimestamp,
        result.valid,
        result.reason or nil,
        LocomotionStateMachine.getState(characterId)
    )
end

function MovementService.handleStrafeOn(
    player: Player,
    characterId: string,
    seq: number,
    serverTimestamp: number,
    direction: Vector3?
)
    LocomotionStateMachine.getOrCreateState(characterId, tostring(player.UserId))
    local result = LocomotionStateMachine.tryStrafe(characterId, direction)
    if result.valid and direction then
        local state = LocomotionStateMachine.getState(characterId)
        if state then
            state.strafeDirection = direction
            state.isStrafeLocked = true
        end
    end
    MovementService.sendUpdate(
        player,
        seq,
        serverTimestamp,
        result.valid,
        result.reason or nil,
        LocomotionStateMachine.getState(characterId)
    )
end

function MovementService.handleStrafeOff(
    player: Player,
    characterId: string,
    seq: number,
    serverTimestamp: number
)
    LocomotionStateMachine.getOrCreateState(characterId, tostring(player.UserId))
    local result = LocomotionStateMachine.exitStrafe(characterId)
    MovementService.sendUpdate(
        player,
        seq,
        serverTimestamp,
        result.valid,
        result.reason or nil,
        LocomotionStateMachine.getState(characterId)
    )
end

-- Send state update to client
function MovementService.sendUpdate(
    player: Player,
    sequenceNumber: number,
    serverTimestamp: number,
    accepted: boolean,
    rejectedReason: string?,
    locomotionState: MovementTypes.CharacterLocomotionState?
)
    local updateRemote = RemoteRegistry.getRemoteEvent('LOCOMOTION_UPDATE')

    local character = player.Character
    local characterId = character and character.Name or ''

    local stamina = StaminaSystem.getStamina(characterId)
    local maxStamina = CombatConfig.stamina.maxStamina
    local staminaPercent = StaminaSystem.getStaminaPercent(characterId)
    local dodgeState = DodgeStateMachine.getState(characterId)
    local dodgeStateStr = dodgeState and dodgeState.state or 'idle'
    local cooldownRemaining = 0
    if dodgeState then
        local now = os.clock()
        cooldownRemaining = math.max(0, dodgeState.cooldownEndTime - now)
    end

    local update: MovementTypes.LocomotionUpdate = {
        sequenceNumber = sequenceNumber,
        serverTimestamp = serverTimestamp,
        accepted = accepted,
        rejectedReason = rejectedReason,
        state = locomotionState and locomotionState.state or 'idle',
        stamina = stamina,
        maxStamina = maxStamina,
        staminaPercent = staminaPercent,
        isSprinting = locomotionState and locomotionState.isSprinting or false,
        isStrafeLocked = locomotionState and locomotionState.isStrafeLocked or false,
        dodgeState = dodgeStateStr,
        cooldownRemaining = cooldownRemaining,
    }

    updateRemote:FireClient(player, update)
end

-- Broadcast updates to all players (throttled to avoid flooding the network)
function MovementService.broadcastUpdates()
    local nowSeconds = os.clock()
    if nowSeconds - _lastBroadcastTime < BROADCAST_INTERVAL then
        return
    end
    _lastBroadcastTime = nowSeconds

    local updateRemote = RemoteRegistry.getRemoteEvent('LOCOMOTION_UPDATE')
    local nowMs = nowSeconds * 1000

    for _, player in ipairs(Players:GetPlayers()) do
        local character = player.Character
        if not character then
            continue
        end

        local characterId = character.Name
        local locState = LocomotionStateMachine.getState(characterId)
        local dodgeState = DodgeStateMachine.getState(characterId)

        local stamina = StaminaSystem.getStamina(characterId)
        local maxStamina = CombatConfig.stamina.maxStamina
        local cooldownRemaining = 0
        if dodgeState then
            cooldownRemaining = math.max(0, dodgeState.cooldownEndTime - nowSeconds)
        end

        local update: MovementTypes.LocomotionUpdate = {
            sequenceNumber = (playerSequence[player] or 0),
            serverTimestamp = nowMs,
            accepted = true,
            rejectedReason = nil,
            state = locState and locState.state or 'idle',
            stamina = stamina,
            maxStamina = maxStamina,
            staminaPercent = StaminaSystem.getStaminaPercent(characterId),
            isSprinting = locState and locState.isSprinting or false,
            isStrafeLocked = locState and locState.isStrafeLocked or false,
            dodgeState = dodgeState and dodgeState.state or 'idle',
            cooldownRemaining = cooldownRemaining,
        }

        updateRemote:FireClient(player, update)
    end
end

-- Get debug info
function MovementService.getDebugInfo(player: Player): { [string]: any }?
    local character = player.Character
    if not character then
        return nil
    end

    local characterId = character.Name
    return {
        locomotion = LocomotionStateMachine.getDebugInfo(characterId),
        dodge = DodgeStateMachine.getDebugInfo(characterId),
        stamina = StaminaSystem.getStamina(characterId),
    }
end

-- Clean up
Players.PlayerRemoving:Connect(function(player)
    playerSequence[player] = nil
end)

return MovementService
