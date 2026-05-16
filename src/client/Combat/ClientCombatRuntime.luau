--[[
    ClientCombatRuntime — Client-side combat engine cho playable prototype V1.
    Chịu trách nhiệm: local state machine, animation, hitcast, VFX/SFX.
    Server là referee nhẹ — client tự quyết feel, server chốt kết quả.

    Nguyên tắc:
    - Input → state change → animation → VFX/SFX → hitcast → send intent
    - Mọi thứ trên diễn ra TRƯỚC KHI server phản hồi
    - Server resolve về thì reconcile nếu cần
]]

local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local UserInputService = game:GetService('UserInputService')
local TweenService = game:GetService('TweenService')
local Workspace = game:GetService('Workspace')
local Debris = game:GetService('Debris')

local CombatGrammar = require(script.Parent.Parent.Parent.Shared.CombatGrammar)
local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)

--------------------------------------------------------------------------------
-- TYPES
--------------------------------------------------------------------------------

export type ClientCombatState = CombatGrammar.CombatStateV1
export type Outcome = CombatGrammar.OutcomeV1

export type RuntimeState = {
    -- Combat state
    combatState: ClientCombatState,
    combatStateStartedAt: number,

    -- Action
    currentActionId: string?,
    currentAction: CombatGrammar.ActionDefV1?,
    actionStartedAt: number,

    -- Parry
    parryStartedAt: number?,
    isInParryPerfectWindow: boolean,

    -- Dodge
    dodgeStartedAt: number?,
    dodgeDirection: Vector3?,

    -- Combo
    comboStep: number,
    comboExpiresAt: number,

    -- Resource (local prediction)
    posture: number,
    maxPosture: number,
    stamina: number,
    maxStamina: number,
    health: number,
    maxHealth: number,

    -- Hitcast cooldown — tránh hit cùng target nhiều lần
    hitCooldowns: { [string]: number },

    -- Server reconciliation
    lastServerResolve: CombatGrammar.CombatResolveV1?,
    lastResolveTime: number,

    -- Debug
    parryWindowOpen: boolean,
    parryProgress: number,
    dodgeProgress: number,
}

--------------------------------------------------------------------------------
-- MODULE
--------------------------------------------------------------------------------

local ClientCombatRuntime = {}
local Runtime = ClientCombatRuntime

-- Runtime state per character
local characterStates: { [string]: RuntimeState } = {}

-- Local player ref
local localPlayer = Players.LocalPlayer

-- Callback registry
local onOutcomeCallbacks: { (outcome: CombatGrammar.CombatResolveV1) -> void } = {}
local onStateChangeCallbacks: { (characterId: string, newState: ClientCombatState, oldState: ClientCombatState) -> void } = {}

--------------------------------------------------------------------------------
-- STATE MANAGEMENT
--------------------------------------------------------------------------------

function Runtime.getOrCreateState(characterId: string): RuntimeState
    if characterStates[characterId] then
        return characterStates[characterId]
    end

    local grammar = CombatGrammar.getResourceConfig()
    local state: RuntimeState = {
        combatState = 'IDLE',
        combatStateStartedAt = os.clock(),
        currentActionId = nil,
        currentAction = nil,
        actionStartedAt = 0,
        parryStartedAt = nil,
        isInParryPerfectWindow = false,
        dodgeStartedAt = nil,
        dodgeDirection = nil,
        comboStep = 0,
        comboExpiresAt = 0,
        posture = grammar.maxPosture,
        maxPosture = grammar.maxPosture,
        stamina = grammar.maxStamina,
        maxStamina = grammar.maxStamina,
        health = 100,
        maxHealth = 100,
        hitCooldowns = {},
        lastServerResolve = nil,
        lastResolveTime = 0,
        parryWindowOpen = false,
        parryProgress = 0,
        dodgeProgress = 0,
    }

    characterStates[characterId] = state
    return state
end

function Runtime.getState(characterId: string): RuntimeState?
    return characterStates[characterId]
end

function Runtime.clearState(characterId: string)
    characterStates[characterId] = nil
end

--------------------------------------------------------------------------------
-- STATE TRANSITION
--------------------------------------------------------------------------------

local function transitionTo(
    state: RuntimeState,
    newCombatState: ClientCombatState,
    clock: number
)
    local oldState = state.combatState
    if oldState == newCombatState then
        return
    end

    state.combatState = newCombatState
    state.combatStateStartedAt = clock

    -- Fire callbacks
    for _, cb in ipairs(onStateChangeCallbacks) do
        local characterName = ''
        local character = localPlayer.Character
        if character then
            characterName = character.Name
        end
        task.spawn(cb, characterName, newCombatState, oldState)
    end
end

--------------------------------------------------------------------------------
-- INPUT → ACTION
--------------------------------------------------------------------------------

function Runtime.attack()
    local characterId = getLocalCharacterId()
    if not characterId then
        return
    end

    local runtimeState = Runtime.getOrCreateState(characterId)
    local now = os.clock()

    -- Không attack được khi đang stunned
    if CombatGrammar.isStunned(runtimeState.combatState) then
        return
    end

    -- Xử lý combo: nếu combo còn hạn, tiếp tục chain
    local actionId = 'sword_light_1'
    if runtimeState.comboStep > 0 and now < runtimeState.comboExpiresAt then
        local nextAction = CombatGrammar.getNextAction(runtimeState.currentActionId or 'sword_light_1')
        if nextAction then
            actionId = nextAction.id
        end
    end

    local actionDef = CombatGrammar.getAction(actionId)
    if not actionDef then
        return
    end

    -- Kiểm tra stamina
    if runtimeState.stamina < actionDef.staminaCost then
        Runtime.playFeedback('insufficient_stamina', characterId)
        return
    end

    -- TRẢI NGHIỆM: transition NGAY
    transitionTo(runtimeState, 'ATTACK_WINDUP', now)
    runtimeState.currentActionId = actionId
    runtimeState.currentAction = actionDef
    runtimeState.actionStartedAt = now

    -- Trừ stamina local
    runtimeState.stamina -= actionDef.staminaCost

    -- Cập nhật combo
    if actionDef.canChain then
        runtimeState.comboStep += 1
        runtimeState.comboExpiresAt = now + CombatGrammar.getActionTotalDuration(actionId) + 0.5
    else
        runtimeState.comboStep = 0
        runtimeState.comboExpiresAt = 0
    end

    -- Gửi intent lên server
    Runtime.sendIntent('attack', {
        comboStep = runtimeState.comboStep,
    })

    -- Trigger animation & VFX
    Runtime.playAttackAnimation(characterId, actionDef)
    Runtime.playAttackVFX(characterId, actionDef)
end

function Runtime.parry()
    local characterId = getLocalCharacterId()
    if not characterId then
        return
    end

    local runtimeState = Runtime.getOrCreateState(characterId)
    local now = os.clock()

    if CombatGrammar.isStunned(runtimeState.combatState) then
        return
    end

    local grammar = CombatGrammar.getParryDef()
    if runtimeState.stamina < 12 then
        Runtime.playFeedback('insufficient_stamina', characterId)
        return
    end

    runtimeState.stamina -= 12
    runtimeState.parryStartedAt = now

    transitionTo(runtimeState, 'PARRY_STARTUP', now)
    Runtime.sendIntent('parry', {})

    -- Parry VFX ngay lập tức
    Runtime.playParryStartupVFX(characterId)
end

function Runtime.dodge(direction: 'forward' | 'backward' | 'left' | 'right')
    local characterId = getLocalCharacterId()
    if not characterId then
        return
    end

    local runtimeState = Runtime.getOrCreateState(characterId)
    local now = os.clock()

    if CombatGrammar.isStunned(runtimeState.combatState) then
        return
    end

    local grammar = CombatGrammar.getDodgeDef()
    if runtimeState.stamina < grammar.staminaCost then
        Runtime.playFeedback('insufficient_stamina', characterId)
        return
    end

    runtimeState.stamina -= grammar.staminaCost
    runtimeState.dodgeStartedAt = now
    runtimeState.dodgeDirection = resolveDodgeDirection(direction)

    transitionTo(runtimeState, 'DODGE_STARTUP', now)
    Runtime.sendIntent('dodge', { dodgeDirection = direction })

    Runtime.playDodgeAnimation(characterId, direction)
    Runtime.playDodgeVFX(characterId)
end

--------------------------------------------------------------------------------
-- SEND INTENT
--------------------------------------------------------------------------------

function Runtime.sendIntent(inputType: string, extra: { [string]: any }?)
    local characterId = getLocalCharacterId()
    if not characterId then
        return
    end

    local comboStep = nil
    local dodgeDirection = nil
    local targetId = nil
    if extra then
        comboStep = extra.comboStep
        dodgeDirection = extra.dodgeDirection
        targetId = extra.targetId
    end

    local intent: CombatGrammar.CombatIntentV1 = {
        playerId = tostring(localPlayer.UserId),
        inputType = inputType :: any,
        sequenceNumber = generateSequenceNumber(),
        clientSendTime = Workspace:GetServerTimeNow(),
        comboStep = comboStep,
        dodgeDirection = dodgeDirection,
        targetId = targetId,
    }

    local remote = RemoteRegistry.getRemoteEvent('COMBAT_INTENT')
    remote:FireServer(intent)
end

--------------------------------------------------------------------------------
-- TICK — chạy trên Heartbeat cho simulation
--------------------------------------------------------------------------------

function Runtime.startTick()
    RunService.Heartbeat:Connect(function(deltaTime)
        Runtime.tick(deltaTime)
    end)
end

function Runtime.tick(deltaTime: number)
    local characterId = getLocalCharacterId()
    if not characterId then
        return
    end

    local state = Runtime.getState(characterId)
    if not state then
        return
    end

    local now = os.clock()
    local grammar = CombatGrammar.getResourceConfig()
    local parryDef = CombatGrammar.getParryDef()
    local dodgeDef = CombatGrammar.getDodgeDef()

    -- === PHASE PROGRESSION ===

    if state.combatState == 'ATTACK_WINDUP' and state.currentAction then
        local elapsed = now - state.actionStartedAt
        if elapsed >= state.currentAction.startup then
            transitionTo(state, 'ATTACK_ACTIVE', now)
            -- Bắt đầu hitcast loop
        end

    elseif state.combatState == 'ATTACK_ACTIVE' and state.currentAction then
        local elapsed = now - state.actionStartedAt - state.currentAction.startup
        if elapsed >= state.currentAction.active then
            transitionTo(state, 'ATTACK_RECOVERY', now)
        else
            -- HITCAST: kiểm tra target trong active frame
            Runtime.tryHitcast(state)
        end

    elseif state.combatState == 'ATTACK_RECOVERY' and state.currentAction then
        local elapsed = now - state.actionStartedAt
            - state.currentAction.startup
            - state.currentAction.active
        if elapsed >= state.currentAction.recovery then
            transitionTo(state, 'IDLE', now)
            state.currentActionId = nil
            state.currentAction = nil
        end

    elseif state.combatState == 'PARRY_STARTUP' then
        local elapsed = now - (state.parryStartedAt or now)
        if elapsed >= parryDef.startup then
            transitionTo(state, 'PARRY_ACTIVE', now)
        end

    elseif state.combatState == 'PARRY_ACTIVE' then
        local parryElapsed = now - (state.parryStartedAt or now) - parryDef.startup
        local perfectEnd = parryDef.activeWindow * parryDef.perfectWindowRatio
        state.isInParryPerfectWindow = parryElapsed <= perfectEnd

        if parryElapsed >= parryDef.activeWindow then
            transitionTo(state, 'PARRY_RECOVERY', now)
            state.parryWindowOpen = false
            state.isInParryPerfectWindow = false
        else
            state.parryWindowOpen = true
            state.parryProgress = parryElapsed / parryDef.activeWindow
        end

    elseif state.combatState == 'PARRY_RECOVERY' then
        local parryElapsed = now - (state.parryStartedAt or now) - parryDef.startup - parryDef.activeWindow
        if parryElapsed >= parryDef.recovery then
            transitionTo(state, 'IDLE', now)
            state.parryStartedAt = nil
        end

    elseif state.combatState == 'DODGE_STARTUP' then
        local elapsed = now - (state.dodgeStartedAt or now)
        if elapsed >= dodgeDef.startup then
            transitionTo(state, 'DODGE_IFRAME', now)
        end

    elseif state.combatState == 'DODGE_IFRAME' then
        local elapsed = now - (state.dodgeStartedAt or now) - dodgeDef.startup
        if elapsed >= dodgeDef.iframeWindow then
            transitionTo(state, 'DODGE_RECOVERY', now)
        else
            state.dodgeProgress = elapsed / (dodgeDef.startup + dodgeDef.iframeWindow)
        end

    elseif state.combatState == 'DODGE_RECOVERY' then
        local elapsed = now - (state.dodgeStartedAt or now)
            - dodgeDef.startup
            - dodgeDef.iframeWindow
        if elapsed >= dodgeDef.recovery then
            transitionTo(state, 'IDLE', now)
            state.dodgeStartedAt = nil
            state.dodgeDirection = nil
        else
            state.dodgeProgress = elapsed / (
                dodgeDef.startup + dodgeDef.iframeWindow + dodgeDef.recovery
            )
        end

    elseif state.combatState == 'STAGGERED' then
        local staggerDuration = 0.8
        if now - state.combatStateStartedAt >= staggerDuration then
            transitionTo(state, 'IDLE', now)
        end

    elseif state.combatState == 'STUNNED' then
        local stunDuration = 1.2
        if now - state.combatStateStartedAt >= stunDuration then
            transitionTo(state, 'IDLE', now)
        end
    end

    -- === RESOURCE REGEN ===
    Runtime.regenerateResources(state, deltaTime, grammar)

    -- === HITCAST COOLDOWN CLEANUP ===
    for targetId, expireTime in pairs(state.hitCooldowns) do
        if now > expireTime then
            state.hitCooldowns[targetId] = nil
        end
    end
end

--------------------------------------------------------------------------------
-- HITCAST — client-side hit detection trong ATTACK_ACTIVE
--------------------------------------------------------------------------------

function Runtime.tryHitcast(state: RuntimeState)
    if not state.currentAction or state.combatState ~= 'ATTACK_ACTIVE' then
        return
    end

    local actionDef = state.currentAction
    local characterId = getLocalCharacterId()
    if not characterId then
        return
    end

    -- Hitbox cooldown: không hit cùng target trong 0.5s
    local now = os.clock()
    local targetId = findNearestTarget(characterId, actionDef.hitbox.range)
    if not targetId then
        return
    end

    -- Check cooldown
    if state.hitCooldowns[targetId] and now < state.hitCooldowns[targetId] then
        return
    end

    -- Gửi HIT_CANDIDATE lên server
    state.hitCooldowns[targetId] = now + 0.5

    local candidate: CombatGrammar.HitCandidateV1 = {
        playerId = tostring(localPlayer.UserId),
        sequenceNumber = generateSequenceNumber(),
        targetId = targetId,
        serverTimeOfHit = Workspace:GetServerTimeNow(),
        actionId = actionDef.id,
        hitboxOffset = nil,
    }

    local remote = RemoteRegistry.getRemoteEvent('COMBAT_HIT_CANDIDATE')
    remote:FireServer(candidate)

    -- LOCAL FEEDBACK: play hit VFX ngay lập tức (sẽ reconcile sau)
    Runtime.playLocalHitConfirm(targetId, actionDef)
end

--------------------------------------------------------------------------------
-- SERVER RESOLVE — reconciliation khi server gửi về
--------------------------------------------------------------------------------

function Runtime.onServerResolve(resolve: CombatGrammar.CombatResolveV1)
    local characterId = getLocalCharacterId()
    if not characterId then
        return
    end

    local state = Runtime.getState(characterId)
    if not state then
        return
    end

    state.lastServerResolve = resolve
    state.lastResolveTime = os.clock()

    -- Nếu là miss nhưng client đã play hit → reconcile
    if resolve.outcome == 'miss' or resolve.outcome == 'parried' or resolve.outcome == 'perfect_parried' then
        -- Rollback: không làm gì nếu outcome là miss/parry
        -- Vì client đã gửi hit candidate nhưng server bảo miss → bỏ qua
    end

    -- Áp dụng resource delta từ server
    if resolve.damageDealt and resolve.targetId then
        -- Defender nhận damage
    end

    -- Fire outcome callbacks (for VFX/SFX layer)
    for _, cb in ipairs(onOutcomeCallbacks) do
        task.spawn(cb, resolve)
    end

    -- Special: stagger / guard break → force state
    if resolve.defenderStaggered then
        -- local player là defender
    end
end

--------------------------------------------------------------------------------
-- REGENERATION
--------------------------------------------------------------------------------

function Runtime.regenerateResources(state: RuntimeState, deltaTime: number, config: CombatGrammar.ResourceConfigV1)
    local now = os.clock()

    -- Stamina regen
    local staminaElapsed = now - math.max(state.lastResolveTime, state.actionStartedAt)
    if staminaElapsed >= config.staminaRecoveryDelay then
        state.stamina = math.min(
            state.maxStamina,
            state.stamina + config.staminaRegenPerSec * deltaTime
        )
    end

    -- Posture regen (bị penalty khi stunned)
    local postureMult = if CombatGrammar.isInCombatAction(state.combatState) then 0.5 else 1.0
    local postureElapsed = now - math.max(state.lastResolveTime, state.actionStartedAt)
    if postureElapsed >= config.postureRecoveryDelay then
        state.posture = math.min(
            state.maxPosture,
            state.posture + config.postureRegenPerSec * postureMult * deltaTime
        )
    end
end

--------------------------------------------------------------------------------
-- VFX / SFX / ANIMATION LAYER
--------------------------------------------------------------------------------

function Runtime.playAttackAnimation(characterId: string, actionDef: CombatGrammar.ActionDefV1)
    local character = Workspace:FindFirstChild(characterId)
    if not character then
        return
    end

    local humanoid = character:FindFirstChildOfClass('Humanoid')
    if not humanoid then
        return
    end

    local animator = humanoid:FindFirstChildOfClass('Animator')
    if not animator then
        return
    end

    -- TODO: Load animation từ rbxassetid
    -- local animation = Instance.new('Animation')
    -- animation.AnimationId = 'rbxassetid://...'
    -- local track = animator:LoadAnimation(animation)
    -- track:Play()
end

function Runtime.playAttackVFX(characterId: string, actionDef: CombatGrammar.ActionDefV1)
    -- TODO: Spawn slash VFX tại tool/hand position
    -- local vfx = swordSlashVFX:Clone()
    -- vfx.Parent = workspace
    -- Debris:AddItem(vfx, 0.5)
end

function Runtime.playLocalHitConfirm(targetId: string, actionDef: CombatGrammar.ActionDefV1)
    -- TODO: Hit flash trên target character
    -- local targetChar = Workspace:FindFirstChild(targetId)
    -- if targetChar then
    --     local flash = Instance.new('Part')
    --     flash.Size = Vector3.new(4, 4, 4)
    --     flash.Transparency = 0.3
    --     flash.BrickColor = BrickColor.new('Bright red')
    --     flash.Anchored = true
    --     flash.CanCollide = false
    --     flash.Parent = Workspace
    --     Debris:AddItem(flash, 0.15)
    -- end

    -- Hitstop: tạm dừng camera/render
    Runtime.applyHitstop(actionDef.hitstop)

    -- Screen shake
    Runtime.applyScreenShake(0.3)
end

function Runtime.playParryStartupVFX(characterId: string)
    -- TODO: Spawn parry-ready glow
end

function Runtime.playDodgeAnimation(characterId: string, direction: string)
    -- TODO: Play dodge animation
end

function Runtime.playDodgeVFX(characterId: string)
    -- TODO: Spawn dodge trail / afterimage
end

function Runtime.playFeedback(type: string, characterId: string)
    -- TODO: Insufficient stamina visual feedback
    -- Ví dụ: stamina bar flash đỏ
end

function Runtime.applyHitstop(duration: number)
    -- Hitstop: tạm dừng update nhẹ trong `duration` giây
    -- Roblox: có thể dùng Task.wait() hoặc giảm tốc độ camera
    if duration > 0 then
        task.wait(duration)
    end
end

function Runtime.applyScreenShake(intensity: number)
    local camera = Workspace.CurrentCamera
    if not camera then
        return
    end

    -- Simple camera shake bằng tweening
    local originalCFrame = camera.CFrame
    local shakeOffset = Vector3.new(
        (math.random() - 0.5) * intensity,
        (math.random() - 0.5) * intensity,
        (math.random() - 0.5) * intensity
    )
    local tween = TweenService:Create(
        camera,
        TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { CFrame = originalCFrame + shakeOffset }
    )
    tween:Play()
end

--------------------------------------------------------------------------------
-- ON_RESOLVE CALLBACK
--------------------------------------------------------------------------------

function Runtime.onResolve(callback: (resolve: CombatGrammar.CombatResolveV1) -> void)
    table.insert(onOutcomeCallbacks, callback)
end

function Runtime.onStateChange(callback: (characterId: string, newState: ClientCombatState, oldState: ClientCombatState) -> void)
    table.insert(onStateChangeCallbacks, callback)
end

--------------------------------------------------------------------------------
-- HELPER
--------------------------------------------------------------------------------

local sequenceNumber = 0

function generateSequenceNumber(): number
    sequenceNumber += 1
    return sequenceNumber
end

function getLocalCharacterId(): string?
    local character = localPlayer.Character
    if not character then
        return nil
    end
    return character.Name
end

function resolveDodgeDirection(direction: string): Vector3
    if direction == 'forward' then
        return Vector3.new(0, 0, -1)
    elseif direction == 'left' then
        return Vector3.new(-1, 0, 0)
    elseif direction == 'right' then
        return Vector3.new(1, 0, 0)
    end
    return Vector3.new(0, 0, 1)
end

function findNearestTarget(characterId: string, range: number): string?
    local character = Workspace:FindFirstChild(characterId)
    if not character then
        return nil
    end

    local rootPart = character:FindFirstChild('HumanoidRootPart')
    if not rootPart then
        return nil
    end

    local nearestTarget: string? = nil
    local nearestDist = range

    for _, otherCharacter in Workspace:GetDescendants() do
        if otherCharacter:IsA('Model') and otherCharacter.Name ~= characterId then
            local otherRoot = otherCharacter:FindFirstChild('HumanoidRootPart')
            if otherRoot then
                local dist = (rootPart.Position - otherRoot.Position).Magnitude
                if dist < nearestDist then
                    nearestDist = dist
                    nearestTarget = otherCharacter.Name
                end
            end
        end
    end

    return nearestTarget
end

--------------------------------------------------------------------------------
-- DEBUG
--------------------------------------------------------------------------------

function Runtime.getDebugPacket(characterId: string): CombatGrammar.DebugPacketV1?
    local state = Runtime.getState(characterId)
    if not state then
        return nil
    end

    local parryDef = CombatGrammar.getParryDef()
    local dodgeDef = CombatGrammar.getDodgeDef()
    local lastServerResolve = state.lastServerResolve
    local pingOk, pingValue = pcall(function()
        return localPlayer:GetNetworkPing()
    end)
    local now = os.clock()

    local parryProgress: number? = nil
    local parryWindowOpen = false
    local inParryStartup = false
    local inParryRecovery = false

    if state.combatState == 'PARRY_STARTUP' then
        inParryStartup = true
    elseif state.combatState == 'PARRY_ACTIVE' then
        parryWindowOpen = true
        parryProgress = state.parryProgress
    elseif state.combatState == 'PARRY_RECOVERY' then
        inParryRecovery = true
    end

    return {
        characterId = characterId,
        combatState = state.combatState,
        movementState = 'IDLE', -- TODO: lấy từ MovementController
        actionId = state.currentActionId,
        phaseProgress = if state.currentAction
            then (os.clock() - state.actionStartedAt) / (
                state.currentAction.startup + state.currentAction.active + state.currentAction.recovery
            )
            else nil,

        parryWindowOpen = parryWindowOpen,
        parryWindowProgress = parryProgress,
        inParryStartup = inParryStartup,
        inParryRecovery = inParryRecovery,

        dodgeIframeActive = state.combatState == 'DODGE_IFRAME',
        dodgePhaseProgress = if state.dodgeStartedAt
            then (os.clock() - state.dodgeStartedAt) / (
                dodgeDef.startup + dodgeDef.iframeWindow + dodgeDef.recovery
            )
            else nil,

        lastOutcome = if lastServerResolve then lastServerResolve.outcome else nil,
        lastServerTimestamp = if lastServerResolve then lastServerResolve.serverTimestamp else nil,

        ping = if pingOk then pingValue else nil,
        serverTimeDelta = Workspace:GetServerTimeNow() - os.clock(),

        posture = state.posture,
        maxPosture = state.maxPosture,
        stamina = state.stamina,
        maxStamina = state.maxStamina,
        health = state.health,
        maxHealth = state.maxHealth,
    }
end

return ClientCombatRuntime
