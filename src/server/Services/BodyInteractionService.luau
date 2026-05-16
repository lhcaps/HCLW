--[[
    BodyInteractionService - lightweight knocked-body carry/grip support for playtests.
]]

local Players = if game then game:GetService('Players') else nil
local RunService = if game then game:GetService('RunService') else nil
local Workspace = if game then game:GetService('Workspace') else nil

local PermadeathService
local TelemetryService

if script then
    PermadeathService = require(script.Parent.Parent.Persistence.PermadeathService)
    TelemetryService = require(script.Parent.TelemetryService)
else
    PermadeathService = require('../Persistence/PermadeathService')
    TelemetryService = require('./TelemetryService')
end

local BodyInteractionService = {}

type CarryState = {
    carrierId: string,
    targetId: string,
}

local carriesByCarrier: { [string]: CarryState } = {}
local carriesByTarget: { [string]: CarryState } = {}
local initialized = false

local BODY_INTERACT_RANGE = 10
local CARRY_OFFSET = CFrame.new(0, 0.2, -2.8)
local DROP_OFFSET = CFrame.new(0, 0, -3.5)

local function getCharacterModel(characterId: string?): Model?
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

local function getRootPart(model: Model?): BasePart?
    if not model then
        return nil
    end

    local root = model:FindFirstChild('HumanoidRootPart')
    if root and root:IsA('BasePart') then
        return root
    end

    return model.PrimaryPart or model:FindFirstChildWhichIsA('BasePart')
end

local function setBodyState(model: Model?, state: string)
    if not model then
        return
    end

    model:SetAttribute('HCLWBodyState', state)
    model:SetAttribute('HCLWInteractable', state ~= 'gripped')
    model:SetAttribute('HCLWCombatTarget', state == 'active')
end

function BodyInteractionService.getBodyState(model: Model?): string
    if not model then
        return 'missing'
    end

    local attrState = model:GetAttribute('HCLWBodyState')
    if type(attrState) == 'string' then
        return attrState
    end

    local deathState = PermadeathService.getState(model.Name)
    if deathState == 'downed' or deathState == 'death_pending' then
        return 'knocked'
    end

    local humanoid = model:FindFirstChildOfClass('Humanoid')
    if humanoid and humanoid.Health <= 0 then
        return 'knocked'
    end

    return 'active'
end

local function clearCarryInternal(targetId: string)
    local carryState = carriesByTarget[targetId]
    if not carryState then
        return
    end

    carriesByTarget[targetId] = nil
    carriesByCarrier[carryState.carrierId] = nil

    local targetModel = getCharacterModel(targetId)
    if targetModel and BodyInteractionService.getBodyState(targetModel) ~= 'gripped' then
        setBodyState(targetModel, 'knocked')
        targetModel:SetAttribute('HCLWCarriedBy', nil)
    end
end

local function resolveBodyTarget(
    actorId: string,
    targetId: string?
): (Model?, BasePart?, BasePart?, string?)
    local actorModel = getCharacterModel(actorId)
    local actorRoot = getRootPart(actorModel)
    if not Workspace or not actorModel or not actorRoot then
        return nil, nil, nil, 'invalid_context'
    end

    if targetId then
        local targetModel = getCharacterModel(targetId)
        local targetRoot = getRootPart(targetModel)
        if not targetModel or not targetRoot then
            return nil, actorRoot, nil, 'no_interaction_target'
        end
        if (targetRoot.Position - actorRoot.Position).Magnitude > BODY_INTERACT_RANGE then
            return nil, actorRoot, nil, 'invalid_target'
        end
        return targetModel, actorRoot, targetRoot, nil
    end

    local bestDistance = BODY_INTERACT_RANGE
    local bestTarget = nil
    local bestTargetRoot = nil

    for _, descendant in ipairs(Workspace:GetDescendants()) do
        if descendant:IsA('Model') and descendant.Name ~= actorId then
            local targetRoot = getRootPart(descendant)
            if targetRoot then
                local bodyState = BodyInteractionService.getBodyState(descendant)
                if bodyState == 'knocked' or bodyState == 'carried' then
                    local distance = (targetRoot.Position - actorRoot.Position).Magnitude
                    if distance <= bestDistance then
                        bestDistance = distance
                        bestTarget = descendant
                        bestTargetRoot = targetRoot
                    end
                end
            end
        end
    end

    if not bestTarget or not bestTargetRoot then
        return nil, actorRoot, nil, 'no_interaction_target'
    end

    return bestTarget, actorRoot, bestTargetRoot, nil
end

function BodyInteractionService.markKnocked(target: Model | string): boolean
    local model = if type(target) == 'string' then getCharacterModel(target) else target
    if not model then
        return false
    end

    clearCarryInternal(model.Name)
    setBodyState(model, 'knocked')
    model:SetAttribute('HCLWCarriedBy', nil)
    return true
end

function BodyInteractionService.dropCarriedBody(actorId: string): (boolean, string, string?)
    local carryState = carriesByCarrier[actorId]
    if not carryState then
        return false, 'invalid_body_state', nil
    end

    local actorModel = getCharacterModel(actorId)
    local actorRoot = getRootPart(actorModel)
    local targetId = carryState.targetId
    local targetModel = getCharacterModel(targetId)

    clearCarryInternal(targetId)

    if actorRoot and targetModel then
        targetModel:PivotTo(actorRoot.CFrame * DROP_OFFSET)
    end

    TelemetryService.emit('body_carry_dropped', {
        actorId = actorId,
        targetId = targetId,
    })

    return true, 'carry_dropped', targetId
end

function BodyInteractionService.carryBody(
    actorId: string,
    targetId: string?
): (boolean, string, string?)
    if carriesByCarrier[actorId] then
        return BodyInteractionService.dropCarriedBody(actorId)
    end

    local targetModel, _, _, reason = resolveBodyTarget(actorId, targetId)
    if not targetModel then
        return false, reason or 'no_interaction_target', nil
    end

    local bodyState = BodyInteractionService.getBodyState(targetModel)
    if bodyState ~= 'knocked' and bodyState ~= 'carried' then
        return false, 'invalid_body_state', nil
    end

    local existingCarry = carriesByTarget[targetModel.Name]
    if existingCarry and existingCarry.carrierId ~= actorId then
        return false, 'body_busy', targetModel.Name
    end

    local carryState = {
        carrierId = actorId,
        targetId = targetModel.Name,
    }

    carriesByCarrier[actorId] = carryState
    carriesByTarget[targetModel.Name] = carryState
    setBodyState(targetModel, 'carried')
    targetModel:SetAttribute('HCLWCarriedBy', actorId)

    TelemetryService.emit('body_carry_started', {
        actorId = actorId,
        targetId = targetModel.Name,
    })

    return true, 'carry_started', targetModel.Name
end

function BodyInteractionService.gripBody(
    actorId: string,
    targetId: string?
): (boolean, string, string?)
    local carryState = carriesByCarrier[actorId]
    local resolvedTargetId = if carryState then carryState.targetId else targetId
    local targetModel, _, _, reason = resolveBodyTarget(actorId, resolvedTargetId)
    if not targetModel then
        return false, reason or 'no_interaction_target', nil
    end

    local bodyState = BodyInteractionService.getBodyState(targetModel)
    if bodyState ~= 'knocked' and bodyState ~= 'carried' then
        return false, 'invalid_body_state', nil
    end

    clearCarryInternal(targetModel.Name)
    setBodyState(targetModel, 'gripped')

    local humanoid = targetModel:FindFirstChildOfClass('Humanoid')
    if humanoid then
        humanoid.Health = 0
    end

    if PermadeathService.getState(targetModel.Name) == 'downed' then
        PermadeathService.markDeathPending(targetModel.Name)
        PermadeathService.resolveDeath(targetModel.Name)
    end

    if targetModel:GetAttribute('HCLWDummyBehavior') ~= nil then
        task.delay(1.25, function()
            if
                targetModel.Parent
                and BodyInteractionService.getBodyState(targetModel) == 'gripped'
            then
                targetModel:Destroy()
            end
        end)
    end

    TelemetryService.emit('body_gripped', {
        actorId = actorId,
        targetId = targetModel.Name,
    })

    return true, 'grip_resolved', targetModel.Name
end

function BodyInteractionService.tryInteract(
    actorId: string,
    targetId: string?
): (boolean, string, string?)
    return BodyInteractionService.carryBody(actorId, targetId)
end

local function updateCarries()
    for actorId, carryState in pairs(carriesByCarrier) do
        local actorModel = getCharacterModel(actorId)
        local actorRoot = getRootPart(actorModel)
        local targetModel = getCharacterModel(carryState.targetId)
        if not actorRoot or not targetModel then
            clearCarryInternal(carryState.targetId)
            continue
        end

        targetModel:PivotTo(actorRoot.CFrame * CARRY_OFFSET)
    end
end

function BodyInteractionService.clearState(characterId: string)
    if carriesByCarrier[characterId] then
        clearCarryInternal(carriesByCarrier[characterId].targetId)
    end

    if carriesByTarget[characterId] then
        clearCarryInternal(characterId)
    end
end

function BodyInteractionService.clearAll()
    local carriedTargetIds = {}
    for targetId in pairs(carriesByTarget) do
        table.insert(carriedTargetIds, targetId)
    end

    for _, targetId in ipairs(carriedTargetIds) do
        clearCarryInternal(targetId)
    end
end

function BodyInteractionService.init()
    if initialized or not RunService then
        return
    end
    initialized = true

    RunService.Heartbeat:Connect(updateCarries)
end

if Players then
    Players.PlayerRemoving:Connect(function(player)
        local character = player.Character
        if character then
            BodyInteractionService.clearState(character.Name)
        end
    end)
end

return BodyInteractionService
