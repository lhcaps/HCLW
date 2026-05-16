local Players = game:GetService('Players')
local UserInputService = game:GetService('UserInputService')

local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)
local InputConfig = require(script.Parent.Parent.Parent.Shared.Config.InputConfig)
local CombatTypes = require(script.Parent.Parent.Parent.Shared.Types.CombatTypes)
local ActionDefinitions = require(script.Parent.Parent.Parent.Shared.Combat.ActionDefinitions)

local CombatController = {}

local localPlayer = Players.LocalPlayer
local nextSequenceNumber = 1
local pendingInputs: { [number]: CombatTypes.CombatInput } = {}
local markerCallbacks: { [string]: (markerId: string) -> () } = {}

local attackTimeline: {
    isAttacking: boolean,
    currentPhase: CombatTypes.CombatPhase,
    phaseStartTime: number,
    moveStartedAt: number,
    currentWeaponId: string,
    currentMoveId: string?,
    currentAttackType: 'attack' | 'heavy_attack' | 'air_attack' | 'downslam',
    currentComboStep: number,
    lastComboAt: number,
    lastMarkerId: string?,
} =
    {
        isAttacking = false,
        currentPhase = 'neutral',
        phaseStartTime = 0,
        moveStartedAt = 0,
        currentWeaponId = 'sword_basic',
        currentMoveId = nil,
        currentAttackType = 'attack',
        currentComboStep = 0,
        lastComboAt = 0,
        lastMarkerId = nil,
    }

local isInputEnabled = true
local combatControllerInitialized = false

local phaseOrder = ActionDefinitions.getPhases()

local function getCharacterId(): string?
    local character = localPlayer.Character
    if not character then
        return nil
    end
    return character.Name
end

local function resetTimeline()
    attackTimeline.isAttacking = false
    attackTimeline.currentPhase = 'neutral'
    attackTimeline.phaseStartTime = 0
    attackTimeline.moveStartedAt = 0
    attackTimeline.currentMoveId = nil
    attackTimeline.currentComboStep = 0
    attackTimeline.lastMarkerId = nil
end

local function getCurrentMove()
    if not attackTimeline.currentMoveId then
        return nil
    end
    return ActionDefinitions.getMoveDefinition(
        attackTimeline.currentWeaponId,
        attackTimeline.currentMoveId
    )
end

local function isTargetCandidate(model: Instance, localCharacter: Model?): boolean
    if not model:IsA('Model') or model == localCharacter then
        return false
    end

    local humanoid = model:FindFirstChildOfClass('Humanoid')
    local rootPart = model:FindFirstChild('HumanoidRootPart')
    if not humanoid or not rootPart or not rootPart:IsA('BasePart') then
        return false
    end

    if humanoid.Health <= 0 then
        return false
    end

    return model:GetAttribute('HCLWCombatTarget') == true
        or Players:GetPlayerFromCharacter(model) ~= nil
end

local function isBodyTargetCandidate(model: Instance, localCharacter: Model?): boolean
    if not model:IsA('Model') or model == localCharacter then
        return false
    end

    local rootPart = model:FindFirstChild('HumanoidRootPart')
    if not rootPart or not rootPart:IsA('BasePart') then
        return false
    end

    local bodyState = model:GetAttribute('HCLWBodyState')
    return bodyState == 'knocked' or bodyState == 'carried'
end

local function isInteractableCandidate(model: Instance, localCharacter: Model?): boolean
    if not model:IsA('Model') or model == localCharacter then
        return false
    end

    local rootPart = model:FindFirstChild('HumanoidRootPart')
    if not rootPart or not rootPart:IsA('BasePart') then
        return false
    end

    return model:GetAttribute('HCLWInteractable') == true
end

local function findNearestTarget(
    maxDistance: number?,
    predicate: (model: Instance, localCharacter: Model?) -> boolean
): string?
    local character = localPlayer.Character
    local rootPart = character and character:FindFirstChild('HumanoidRootPart')
    if not rootPart or not rootPart:IsA('BasePart') then
        return nil
    end

    local bestDistance = maxDistance or 18
    local bestTargetId = nil

    for _, descendant in ipairs(workspace:GetDescendants()) do
        if predicate(descendant, character) then
            local candidateRoot = descendant:FindFirstChild('HumanoidRootPart')
            if candidateRoot and candidateRoot:IsA('BasePart') then
                local distance = (candidateRoot.Position - rootPart.Position).Magnitude
                if distance <= bestDistance then
                    bestDistance = distance
                    bestTargetId = descendant.Name
                end
            end
        end
    end

    return bestTargetId
end

function CombatController.getDirectionLabel(
    moveVector: Vector3
): 'forward' | 'backward' | 'left' | 'right'
    if math.abs(moveVector.X) > math.abs(moveVector.Z) then
        if moveVector.X >= 0 then
            return 'right'
        end
        return 'left'
    end

    if moveVector.Z <= 0 then
        return 'forward'
    end
    return 'backward'
end

function CombatController.getMovementDirection(): Vector3
    local moveVector = Vector3.new(0, 0, 0)

    if UserInputService:IsKeyDown(InputConfig.movement.forward) then
        moveVector = moveVector + Vector3.new(0, 0, -1)
    end
    if UserInputService:IsKeyDown(InputConfig.movement.backward) then
        moveVector = moveVector + Vector3.new(0, 0, 1)
    end
    if UserInputService:IsKeyDown(InputConfig.movement.left) then
        moveVector = moveVector + Vector3.new(-1, 0, 0)
    end
    if UserInputService:IsKeyDown(InputConfig.movement.right) then
        moveVector = moveVector + Vector3.new(1, 0, 0)
    end

    local camera = workspace.CurrentCamera
    if camera and moveVector.Magnitude > 0 then
        local world = camera.CFrame:VectorToWorldSpace(moveVector)
        moveVector = Vector3.new(world.X, 0, world.Z)
        if moveVector.Magnitude > 0 then
            moveVector = moveVector.Unit
        end
    end

    return moveVector
end

function CombatController.getNearestCombatTarget(maxDistance: number?): string?
    return findNearestTarget(maxDistance, isTargetCandidate)
end

function CombatController.getNearestBodyTarget(maxDistance: number?): string?
    return findNearestTarget(maxDistance or 10, isBodyTargetCandidate)
end

function CombatController.getNearestInteractable(maxDistance: number?): string?
    return findNearestTarget(maxDistance or 8, isInteractableCandidate)
end

function CombatController.init()
    if combatControllerInitialized then
        return
    end
    combatControllerInitialized = true

    local resultRemote = RemoteRegistry.getRemoteEvent('COMBAT_RESULT')
    resultRemote.OnClientEvent:Connect(function(result: CombatTypes.CombatInputResult)
        CombatController.onCombatResult(result)
    end)

    local traceRemote = RemoteRegistry.getRemoteEvent('COMBAT_TRACE')
    traceRemote.OnClientEvent:Connect(function(payload)
        CombatController.onCombatTrace(payload)
    end)

    CombatController.setWeapon('sword_basic')
end

function CombatController.setWeapon(weaponId: string)
    if ActionDefinitions.getWeaponDefinitions(weaponId) then
        attackTimeline.currentWeaponId = weaponId
    end
end

local function nextInputBase(inputType: CombatTypes.CombatInputType): CombatTypes.CombatInput
    return {
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = nextSequenceNumber,
        clientTimestamp = os.clock() * 1000,
        inputType = inputType,
        attackIndex = nil,
        comboStep = nil,
        parryDirection = nil,
        dodgeDirection = nil,
        targetId = nil,
        cancelSource = nil,
        actionId = attackTimeline.currentMoveId,
        phaseHint = attackTimeline.currentPhase,
        clientCorrelationId = string.format('client-%d', nextSequenceNumber),
    }
end

local function queueInput(input: CombatTypes.CombatInput)
    pendingInputs[input.sequenceNumber] = input
    nextSequenceNumber += 1
    CombatController.fireInput(input)
end

local function beginPredictedMove(
    inputType: 'attack' | 'heavy_attack' | 'air_attack' | 'downslam',
    moveId: string?,
    comboStep: number?
)
    attackTimeline.isAttacking = moveId ~= nil
    attackTimeline.currentMoveId = moveId
    attackTimeline.currentAttackType = inputType
    attackTimeline.currentComboStep = comboStep or 0
    if comboStep and comboStep > 0 then
        attackTimeline.lastComboAt = os.clock()
    end
    attackTimeline.currentPhase = 'startup'
    attackTimeline.phaseStartTime = os.clock()
    attackTimeline.moveStartedAt = os.clock()
    attackTimeline.lastMarkerId = if moveId then string.format('%s:startup', moveId) else nil
end

local function getPredictedNextComboStep(): number
    local comboLength = ActionDefinitions.getComboLength(attackTimeline.currentWeaponId)
    if comboLength <= 1 then
        return 1
    end

    if
        attackTimeline.currentComboStep <= 0
        or os.clock() - attackTimeline.lastComboAt
            > ActionDefinitions.getComboResetWindow(attackTimeline.currentWeaponId)
    then
        return 1
    end

    if attackTimeline.currentComboStep >= comboLength then
        return 1
    end

    return attackTimeline.currentComboStep + 1
end

function CombatController.sendAttack(targetId: string?)
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('attack')
    local comboStep = getPredictedNextComboStep()
    local moveId = ActionDefinitions.getComboMoveId(attackTimeline.currentWeaponId, comboStep)
    input.attackIndex = 1
    input.comboStep = comboStep
    input.targetId = targetId or CombatController.getNearestCombatTarget()
    input.actionId = moveId
    queueInput(input)
    beginPredictedMove('attack', moveId, comboStep)
end

function CombatController.sendHeavyAttack(targetId: string?)
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('heavy_attack')
    input.attackIndex = 1
    input.comboStep = 1
    input.targetId = targetId or CombatController.getNearestCombatTarget()
    input.actionId =
        ActionDefinitions.getDefaultMoveId(attackTimeline.currentWeaponId, 'heavy_attack')
    queueInput(input)
    beginPredictedMove('heavy_attack', input.actionId, 0)
end

function CombatController.sendCritical(targetId: string?)
    CombatController.sendHeavyAttack(targetId)
end

function CombatController.sendAirAttack(targetId: string?)
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('air_attack')
    input.targetId = targetId or CombatController.getNearestCombatTarget()
    input.actionId =
        ActionDefinitions.getDefaultMoveId(attackTimeline.currentWeaponId, 'air_attack')
    queueInput(input)
    beginPredictedMove('air_attack', input.actionId, 0)
end

function CombatController.sendDownslam(targetId: string?)
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('downslam')
    input.targetId = targetId or CombatController.getNearestCombatTarget()
    input.actionId = ActionDefinitions.getDefaultMoveId(attackTimeline.currentWeaponId, 'downslam')
    queueInput(input)
    beginPredictedMove('downslam', input.actionId, 0)
end

function CombatController.sendVent()
    if not localPlayer.Character then
        return
    end

    queueInput(nextInputBase('vent'))
end

function CombatController.sendFeint()
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('feint')
    input.cancelSource = 'feint'
    queueInput(input)
end

function CombatController.sendInteract(targetId: string?)
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('interact')
    input.targetId = targetId or CombatController.getNearestInteractable()
    queueInput(input)
end

function CombatController.sendCarryBody(targetId: string?)
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('carry_body')
    input.targetId = targetId or CombatController.getNearestBodyTarget()
    queueInput(input)
end

function CombatController.sendGripBody(targetId: string?)
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('grip_body')
    input.targetId = targetId or CombatController.getNearestBodyTarget()
    queueInput(input)
end

function CombatController.fireInput(input: CombatTypes.CombatInput)
    if not isInputEnabled then
        return
    end

    local combatInputRemote = RemoteRegistry.getRemoteEvent('COMBAT_INPUT')
    combatInputRemote:FireServer(input)
end

function CombatController.onCombatTrace(payload)
    local characterId = getCharacterId()
    if not characterId or payload.sourceId ~= characterId then
        return
    end

    if payload.moveId then
        attackTimeline.currentMoveId = payload.moveId
        local comboStep =
            ActionDefinitions.getComboStepForMove(attackTimeline.currentWeaponId, payload.moveId)
        if comboStep then
            attackTimeline.currentComboStep = comboStep
            attackTimeline.lastComboAt = os.clock()
        end
    end

    if payload.markerId then
        attackTimeline.lastMarkerId = payload.markerId
        for _, callback in pairs(markerCallbacks) do
            callback(payload.markerId)
        end
    end

    local resultingPhase = payload.resultingPhase or payload.phase
    if resultingPhase then
        attackTimeline.currentPhase = resultingPhase
        attackTimeline.phaseStartTime = os.clock()
        if resultingPhase ~= 'neutral' then
            attackTimeline.isAttacking = true
        end
    end

    if payload.eventType == 'feint_accepted' then
        attackTimeline.currentPhase = 'exit'
        attackTimeline.phaseStartTime = os.clock()
    elseif payload.eventType == 'combat_resolved' and payload.resultingPhase == 'neutral' then
        resetTimeline()
    end
end

function CombatController.onCombatResult(result: CombatTypes.CombatInputResult)
    local sentInput = pendingInputs[result.sequenceNumber]
    pendingInputs[result.sequenceNumber] = nil

    if not result.accepted then
        if
            sentInput
            and (sentInput.inputType == 'attack' or sentInput.inputType == 'heavy_attack' or sentInput.inputType == 'air_attack' or sentInput.inputType == 'downslam')
            and attackTimeline.isAttacking
        then
            resetTimeline()
        end
        return
    end

    if result.markerId then
        attackTimeline.lastMarkerId = result.markerId
    end

    if result.resultingPhase then
        attackTimeline.currentPhase = result.resultingPhase
        attackTimeline.phaseStartTime = os.clock()
        attackTimeline.isAttacking = result.resultingPhase ~= 'neutral'
    end

    if result.outcome == 'feint_accepted' then
        attackTimeline.currentPhase = 'exit'
        attackTimeline.phaseStartTime = os.clock()
        attackTimeline.isAttacking = true
    elseif result.outcome == 'attack_started' or result.outcome == 'attack_queued' then
        attackTimeline.isAttacking = true
    end
end

function CombatController.onAnimationMarker(callback: (markerId: string) -> ())
    markerCallbacks[tostring(callback)] = callback
end

function CombatController.setInputEnabled(enabled: boolean)
    isInputEnabled = enabled
end

function CombatController.getInputEnabled(): boolean
    return isInputEnabled
end

function CombatController.updateTimeline()
    if not attackTimeline.isAttacking then
        return
    end

    local move = getCurrentMove()
    if not move then
        resetTimeline()
        return
    end

    local phaseDuration = move.phaseDurations[attackTimeline.currentPhase]
    if not phaseDuration or phaseDuration <= 0 then
        return
    end

    if os.clock() - attackTimeline.phaseStartTime < phaseDuration then
        return
    end

    local currentIndex = 1
    for index, phase in ipairs(phaseOrder) do
        if phase == attackTimeline.currentPhase then
            currentIndex = index
            break
        end
    end

    local nextPhase = phaseOrder[currentIndex + 1] or 'neutral'
    attackTimeline.currentPhase = nextPhase :: any
    attackTimeline.phaseStartTime = os.clock()

    if nextPhase == 'neutral' then
        resetTimeline()
    end
end

function CombatController.sendParry(direction: 'left' | 'right' | 'high' | 'low')
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('parry')
    input.parryDirection = direction
    queueInput(input)
end

function CombatController.sendDodge(direction: 'forward' | 'backward' | 'left' | 'right')
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('dodge')
    input.dodgeDirection = direction
    queueInput(input)
end

function CombatController.sendDodgeCancel(
    source: 'attack' | 'parry' | 'block' | 'feint',
    direction: 'forward' | 'backward' | 'left' | 'right'?
)
    if not localPlayer.Character then
        return
    end

    local input = nextInputBase('dodge_cancel')
    input.cancelSource = source
    input.dodgeDirection = direction or 'backward'
    queueInput(input)
end

function CombatController.sendBlockOn()
    if not localPlayer.Character then
        return
    end

    queueInput(nextInputBase('block_on'))
end

function CombatController.sendBlockOff()
    if not localPlayer.Character then
        return
    end

    queueInput(nextInputBase('block_off'))
end

function CombatController.getCurrentPhase(): string
    return attackTimeline.currentPhase
end

function CombatController.getPendingInputsCount(): number
    local count = 0
    for _ in pairs(pendingInputs) do
        count += 1
    end
    return count
end

function CombatController.getDebugInfo(): { [string]: any }
    return {
        isAttacking = attackTimeline.isAttacking,
        currentPhase = attackTimeline.currentPhase,
        currentWeapon = attackTimeline.currentWeaponId,
        moveId = attackTimeline.currentMoveId,
        attackType = attackTimeline.currentAttackType,
        comboStep = attackTimeline.currentComboStep,
        lastMarkerId = attackTimeline.lastMarkerId,
        pendingInputs = CombatController.getPendingInputsCount(),
    }
end

return CombatController
