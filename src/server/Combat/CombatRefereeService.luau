--[[
    CombatRefereeService — Server-side lightweight referee.
    KHÔNG simulate toàn bộ combat. Chỉ:
    1. Validate intent: state, cooldown, range, phase
    2. Resolve hit candidate
    3. Broadcast kết quả

    Tất cả feel (animation, VFX, SFX) do client quản lý trước.
    Server chỉ là vị trọng tài cuối cùng.
]]

local Players = game:GetService('Players')
local RunService = game:GetService('RunService')
local Workspace = game:GetService('Workspace')

local CombatGrammar = require(script.Parent.Parent.Parent.Shared.CombatGrammar)
local RemoteRegistry = require(script.Parent.Parent.Parent.Shared.Net.RemoteRegistry)

--------------------------------------------------------------------------------
-- TYPES (local alias)
--------------------------------------------------------------------------------

type CombatStateV1 = CombatGrammar.CombatStateV1
type OutcomeV1 = CombatGrammar.OutcomeV1
type CombatIntentV1 = CombatGrammar.CombatIntentV1
type HitCandidateV1 = CombatGrammar.HitCandidateV1
type CombatResolveV1 = CombatGrammar.CombatResolveV1
type ActionDefV1 = CombatGrammar.ActionDefV1
type ResourceConfigV1 = CombatGrammar.ResourceConfigV1

--------------------------------------------------------------------------------
-- MODULE
--------------------------------------------------------------------------------

local CombatRefereeService = {}

--------------------------------------------------------------------------------
-- CHARACTER STATE (server-side)
--------------------------------------------------------------------------------

type ServerCharacterState = {
    characterId: string,
    playerId: string,

    -- Combat state
    combatState: CombatStateV1,
    combatStateStartedAt: number,
    currentActionId: string?,

    -- Parry tracking
    parryStartedAt: number?,

    -- Dodge tracking
    dodgeStartedAt: number?,

    -- Resources
    health: number,
    maxHealth: number,
    posture: number,
    maxPosture: number,
    stamina: number,
    maxStamina: number,

    -- Cooldowns
    lastDodgeAt: number,
    lastAttackAt: number,
    lastParryAt: number,

    -- Combat tag: đang trong combat
    isTagged: boolean,
    lastTaggedAt: number,
}

local characterStates: { [string]: ServerCharacterState } = {}
local sequenceCounter = 0

--------------------------------------------------------------------------------
-- INIT
--------------------------------------------------------------------------------

function CombatRefereeService.init()
    -- Register remote handlers
    local intentRemote = RemoteRegistry.getRemoteEvent('COMBAT_INTENT')
    intentRemote.OnServerEvent:Connect(function(player, intent: CombatIntentV1)
        CombatRefereeService.onIntent(player, intent)
    end)

    local candidateRemote = RemoteRegistry.getRemoteEvent('COMBAT_HIT_CANDIDATE')
    candidateRemote.OnServerEvent:Connect(function(player, candidate: HitCandidateV1)
        CombatRefereeService.onHitCandidate(player, candidate)
    end)

    -- Start server tick
    CombatRefereeService.startTick()

    print('[CombatReferee] Initialized — running in lightweight referee mode')
end

function CombatRefereeService.startTick()
    RunService.Heartbeat:Connect(function(deltaTime)
        CombatRefereeService.tick(deltaTime)
    end)
end

function CombatRefereeService.queueSyntheticAttack(
    attackerId: string,
    targetId: string?,
    weaponId: string?,
    inputType: 'attack' | 'parry' | 'dodge'?
): (boolean, string?)
    -- Tạo state cho attacker nếu chưa có (cho dummy/NPC)
    CombatRefereeService.getOrCreateState(attackerId, `synthetic_{attackerId}`)

    local state = characterStates[attackerId]
    if not state then
        return false, 'no_state'
    end

    local resolvedInputType = inputType or 'attack'
    local now = os.clock()

    if resolvedInputType == 'attack' then
        local actionDef = CombatGrammar.getAction('sword_light_1')
        if not actionDef then
            return false, 'no_action_def'
        end

        if state.stamina < actionDef.staminaCost then
            return false, 'insufficient_stamina'
        end

        state.stamina -= actionDef.staminaCost
        state.combatState = 'ATTACK_WINDUP'
        state.combatStateStartedAt = now
        state.currentActionId = 'sword_light_1'
        state.lastAttackAt = now

        return true, nil
    elseif resolvedInputType == 'parry' then
        local grammar = CombatGrammar.getResourceConfig()
        if state.stamina < 12 then
            return false, 'insufficient_stamina'
        end

        state.stamina -= 12
        state.combatState = 'PARRY_STARTUP'
        state.combatStateStartedAt = now
        state.parryStartedAt = now

        return true, nil
    elseif resolvedInputType == 'dodge' then
        local dodgeDef = CombatGrammar.getDodgeDef()
        if state.stamina < dodgeDef.staminaCost then
            return false, 'insufficient_stamina'
        end

        state.stamina -= dodgeDef.staminaCost
        state.combatState = 'DODGE_STARTUP'
        state.combatStateStartedAt = now
        state.dodgeStartedAt = now

        return true, nil
    end

    return false, 'unknown_input'
end

function CombatRefereeService.tick(deltaTime: number)
    local now = os.clock()
    local config = CombatGrammar.getResourceConfig()

    -- Regenerate resources cho all characters
    for characterId, state in pairs(characterStates) do
        -- Stamina regen
        local staminaElapsed = now - math.max(state.lastAttackAt, state.combatStateStartedAt)
        if staminaElapsed >= config.staminaRecoveryDelay then
            state.stamina = math.min(
                state.maxStamina,
                state.stamina + config.staminaRegenPerSec * deltaTime
            )
        end

        -- Posture regen
        local postureElapsed = now - math.max(state.lastAttackAt, state.combatStateStartedAt)
        if postureElapsed >= config.postureRecoveryDelay then
            local mult = if CombatGrammar.isInCombatAction(state.combatState) then 0.5 else 1.0
            state.posture = math.min(
                state.maxPosture,
                state.posture + config.postureRegenPerSec * mult * deltaTime
            )
        end

        -- Combat tag decay
        if state.isTagged and (now - state.lastTaggedAt) > 8.0 then
            state.isTagged = false
        end
    end
end

--------------------------------------------------------------------------------
-- STATE MANAGEMENT
--------------------------------------------------------------------------------

function CombatRefereeService.getOrCreateState(characterId: string, playerId: string): ServerCharacterState
    if characterStates[characterId] then
        return characterStates[characterId]
    end

    local config = CombatGrammar.getResourceConfig()
    local state: ServerCharacterState = {
        characterId = characterId,
        playerId = playerId,
        combatState = 'IDLE',
        combatStateStartedAt = os.clock(),
        currentActionId = nil,
        parryStartedAt = nil,
        dodgeStartedAt = nil,
        health = 100,
        maxHealth = 100,
        posture = config.maxPosture,
        maxPosture = config.maxPosture,
        stamina = config.maxStamina,
        maxStamina = config.maxStamina,
        lastDodgeAt = 0,
        lastAttackAt = 0,
        lastParryAt = 0,
        isTagged = false,
        lastTaggedAt = 0,
    }

    characterStates[characterId] = state
    return state
end

function CombatRefereeService.getState(characterId: string): ServerCharacterState?
    return characterStates[characterId]
end

function CombatRefereeService.clearState(characterId: string)
    characterStates[characterId] = nil
end

--------------------------------------------------------------------------------
-- PLAYER SETUP
--------------------------------------------------------------------------------

Players.PlayerAdded:Connect(function(player)
    player.CharacterAdded:Connect(function(character)
        local characterId = character.Name
        local playerId = tostring(player.UserId)
        CombatRefereeService.getOrCreateState(characterId, playerId)
    end)
end)

Players.PlayerRemoving:Connect(function(player)
    local character = player.Character
    if character then
        CombatRefereeService.clearState(character.Name)
    end
end)

--------------------------------------------------------------------------------
-- ON INTENT
--------------------------------------------------------------------------------

function CombatRefereeService.onIntent(player: Player, intent: CombatIntentV1)
    local character = player.Character
    local characterId = character and character.Name
    if not characterId then
        return
    end

    local state = CombatRefereeService.getOrCreateState(characterId, tostring(player.UserId))
    local grammar = CombatGrammar.getResourceConfig()
    local parryDef = CombatGrammar.getParryDef()
    local dodgeDef = CombatGrammar.getDodgeDef()
    local now = os.clock()

    sequenceCounter += 1
    local correlationId = `ref_{sequenceCounter}_{characterId}`

    if intent.inputType == 'attack' then
        CombatRefereeService.handleAttack(state, intent, grammar, now, correlationId)
    elseif intent.inputType == 'parry' then
        CombatRefereeService.handleParry(state, intent, grammar, parryDef, now, correlationId)
    elseif intent.inputType == 'dodge' then
        CombatRefereeService.handleDodge(state, intent, grammar, dodgeDef, now, correlationId)
    end

    -- Broadcast character state
    CombatRefereeService.broadcastStateUpdate()
end

function CombatRefereeService.handleAttack(
    state: ServerCharacterState,
    intent: CombatIntentV1,
    grammar: ResourceConfigV1,
    now: number,
    correlationId: string
)
    -- Validate: không attack được khi stunned
    if CombatGrammar.isStunned(state.combatState) then
        return
    end

    -- Validate: cooldown
    if state.combatState ~= 'IDLE' and state.combatState ~= 'ATTACK_RECOVERY' then
        -- Cho phép buffered attack
    end

    -- Xác định action: dùng comboStep hoặc mặc định
    local actionId = 'sword_light_1'
    if intent.comboStep and intent.comboStep > 0 then
        -- Combo chain
        local nextAction = CombatGrammar.getNextAction(state.currentActionId or 'sword_light_1')
        if nextAction then
            actionId = nextAction.id
        end
    end

    local actionDef = CombatGrammar.getAction(actionId)
    if not actionDef then
        actionDef = CombatGrammar.getAction('sword_light_1')
        actionId = 'sword_light_1'
    end

    -- Validate: stamina
    if state.stamina < actionDef.staminaCost then
        -- Reject: insufficient stamina
        CombatRefereeService.broadcastResolve(correlationId, state.characterId, nil, actionId, 'none', grammar)
        return
    end

    -- Consume stamina
    state.stamina -= actionDef.staminaCost
    state.combatState = 'ATTACK_WINDUP'
    state.combatStateStartedAt = now
    state.currentActionId = actionId
    state.lastAttackAt = now
end

function CombatRefereeService.handleParry(
    state: ServerCharacterState,
    intent: CombatIntentV1,
    grammar: ResourceConfigV1,
    parryDef: CombatGrammar.ParryDefV1,
    now: number,
    correlationId: string
)
    if CombatGrammar.isStunned(state.combatState) then
        return
    end

    if state.stamina < 12 then
        CombatRefereeService.broadcastResolve(correlationId, state.characterId, nil, '', 'none', grammar)
        return
    end

    state.stamina -= 12
    state.combatState = 'PARRY_STARTUP'
    state.combatStateStartedAt = now
    state.parryStartedAt = now
    state.lastParryAt = now
end

function CombatRefereeService.handleDodge(
    state: ServerCharacterState,
    intent: CombatIntentV1,
    grammar: ResourceConfigV1,
    dodgeDef: CombatGrammar.DodgeDefV1,
    now: number,
    correlationId: string
)
    if CombatGrammar.isStunned(state.combatState) then
        return
    end

    -- Rate limit: tối đa 3 dodge/giây
    if (now - state.lastDodgeAt) < 0.33 then
        return
    end

    if state.stamina < dodgeDef.staminaCost then
        CombatRefereeService.broadcastResolve(correlationId, state.characterId, nil, '', 'none', grammar)
        return
    end

    state.stamina -= dodgeDef.staminaCost
    state.combatState = 'DODGE_STARTUP'
    state.combatStateStartedAt = now
    state.dodgeStartedAt = now
    state.lastDodgeAt = now
end

--------------------------------------------------------------------------------
-- ON HIT CANDIDATE — đây là chỗ quan trọng nhất của referee
--------------------------------------------------------------------------------

function CombatRefereeService.onHitCandidate(player: Player, candidate: HitCandidateV1)
    local character = player.Character
    local attackerId = character and character.Name
    if not attackerId then
        return
    end

    local attackerState = CombatRefereeService.getState(attackerId)
    local defenderState = CombatRefereeService.getState(candidate.targetId)
    local grammar = CombatGrammar.getResourceConfig()
    local now = os.clock()

    sequenceCounter += 1
    local correlationId = `hit_{sequenceCounter}_{attackerId}`

    if not attackerState then
        return
    end

    local actionDef = CombatGrammar.getAction(candidate.actionId)
    if not actionDef then
        -- Unknown action
        CombatRefereeService.broadcastResolve(correlationId, attackerId, candidate.targetId, candidate.actionId, 'miss', grammar)
        return
    end

    -- === VALIDATION GATES ===

    -- Gate 1: Attacker đang ở trạng thái hợp lệ?
    if attackerState.combatState ~= 'ATTACK_ACTIVE' then
        CombatRefereeService.broadcastResolve(correlationId, attackerId, candidate.targetId, candidate.actionId, 'miss', grammar)
        return
    end

    -- Gate 2: Timestamp khớp với active frame?
    local actionElapsed = now - attackerState.combatStateStartedAt - actionDef.startup
    local activeStart = actionDef.startup
    local activeEnd = actionDef.startup + actionDef.active

    if actionElapsed < 0 or actionElapsed > actionDef.active then
        -- Out of active window
        CombatRefereeService.broadcastResolve(correlationId, attackerId, candidate.targetId, candidate.actionId, 'miss', grammar)
        return
    end

    -- Gate 3: Target tồn tại?
    if not defenderState then
        -- Target không trong hệ thống — whiff
        CombatRefereeService.broadcastResolve(correlationId, attackerId, candidate.targetId, candidate.actionId, 'miss', grammar)
        return
    end

    -- Gate 4: Target đang ở trạng thái invulnerable?
    if CombatGrammar.isStunned(defenderState.combatState) then
        -- Stunned không thể bị attack
        CombatRefereeService.broadcastResolve(correlationId, attackerId, candidate.targetId, candidate.actionId, 'miss', grammar)
        return
    end

    -- Gate 5: Target đang dodge iframe?
    if defenderState.combatState == 'DODGE_IFRAME' then
        CombatRefereeService.broadcastResolve(correlationId, attackerId, candidate.targetId, candidate.actionId, 'dodged', grammar)
        return
    end

    -- Gate 6: Target đang parry?
    local parryDef = CombatGrammar.getParryDef()
    local defenderIsParrying = defenderState.combatState == 'PARRY_ACTIVE'

    if defenderIsParrying then
        local parryElapsed = now - (defenderState.parryStartedAt or now) - parryDef.startup
        local perfectEnd = parryDef.activeWindow * parryDef.perfectWindowRatio

        if parryElapsed >= 0 and parryElapsed <= parryDef.activeWindow then
            local parryOutcome: OutcomeV1 = if parryElapsed <= perfectEnd
                then 'perfect_parried'
                else 'parried'

            -- Parry thành công
            CombatRefereeService.broadcastResolve(correlationId, attackerId, candidate.targetId, candidate.actionId, parryOutcome, grammar)

            -- Attacker bị posture penalty
            local matrix = CombatGrammar.getPostureDelta(parryOutcome)
            if matrix then
                attackerState.posture += matrix.attackerDelta
                attackerState.posture = math.max(0, attackerState.posture)
            end

            -- Defender được posture refund
            if matrix then
                defenderState.posture = math.min(
                    defenderState.maxPosture,
                    defenderState.posture + matrix.defenderDelta
                )
            end

            -- Defender out of parry state
            defenderState.combatState = 'PARRY_RECOVERY'
            defenderState.combatStateStartedAt = now

            -- Combat tag
            CombatRefereeService.tag(attackerId, candidate.targetId)

            return
        end
    end

    -- Gate 7: Target đang block? (V2 mới thêm)

    -- === HIT ĐƯỢC XÁC NHẬN ===
    local damage = actionDef.damage
    local postureDamage = actionDef.postureDamage

    -- Kiểm tra guard break
    defenderState.posture -= postureDamage
    attackerState.health -= damage

    local outcome: OutcomeV1 = 'hit'

    -- Check stagger
    if defenderState.posture <= 0 then
        defenderState.combatState = 'STAGGERED'
        defenderState.combatStateStartedAt = now
        defenderState.posture = defenderState.maxPosture * 0.5
        outcome = 'stagger'
    end

    -- Attacker hit → posture recovery penalty
    attackerState.posture = math.max(0, attackerState.posture)
    if CombatGrammar.isStunned(attackerState.combatState) then
        attackerState.posture *= 0.35
    end

    CombatRefereeService.broadcastResolve(correlationId, attackerId, candidate.targetId, candidate.actionId, outcome, grammar)
    CombatRefereeService.tag(attackerId, candidate.targetId)
end

--------------------------------------------------------------------------------
-- PHASE PROGRESSION — cập nhật state machine đơn giản
--------------------------------------------------------------------------------

function CombatRefereeService.updateCombatPhase(state: ServerCharacterState, now: number)
    local actionDef = if state.currentActionId
        then CombatGrammar.getAction(state.currentActionId)
        else nil
    local parryDef = CombatGrammar.getParryDef()
    local dodgeDef = CombatGrammar.getDodgeDef()
    local grammar = CombatGrammar.getResourceConfig()

    if state.combatState == 'ATTACK_WINDUP' and actionDef then
        local elapsed = now - state.combatStateStartedAt
        if elapsed >= actionDef.startup then
            state.combatState = 'ATTACK_ACTIVE'
            state.combatStateStartedAt = now
        end

    elseif state.combatState == 'ATTACK_ACTIVE' and actionDef then
        local elapsed = now - state.combatStateStartedAt - actionDef.startup
        if elapsed >= actionDef.active then
            state.combatState = 'ATTACK_RECOVERY'
            state.combatStateStartedAt = now
        end

    elseif state.combatState == 'ATTACK_RECOVERY' and actionDef then
        local elapsed = now - state.combatStateStartedAt - actionDef.startup - actionDef.active
        if elapsed >= actionDef.recovery then
            state.combatState = 'IDLE'
            state.combatStateStartedAt = now
            state.currentActionId = nil
        end

    elseif state.combatState == 'PARRY_STARTUP' then
        local elapsed = now - state.combatStateStartedAt
        if elapsed >= parryDef.startup then
            state.combatState = 'PARRY_ACTIVE'
            state.combatStateStartedAt = now
        end

    elseif state.combatState == 'PARRY_ACTIVE' then
        local elapsed = now - state.combatStateStartedAt - parryDef.startup
        if elapsed >= parryDef.activeWindow then
            state.combatState = 'PARRY_RECOVERY'
            state.combatStateStartedAt = now
        end

    elseif state.combatState == 'PARRY_RECOVERY' then
        local elapsed = now - state.combatStateStartedAt - parryDef.startup - parryDef.activeWindow
        if elapsed >= parryDef.recovery then
            state.combatState = 'IDLE'
            state.combatStateStartedAt = now
            state.parryStartedAt = nil
        end

    elseif state.combatState == 'DODGE_STARTUP' then
        local elapsed = now - state.combatStateStartedAt
        if elapsed >= dodgeDef.startup then
            state.combatState = 'DODGE_IFRAME'
            state.combatStateStartedAt = now
        end

    elseif state.combatState == 'DODGE_IFRAME' then
        local elapsed = now - state.combatStateStartedAt - dodgeDef.startup
        if elapsed >= dodgeDef.iframeWindow then
            state.combatState = 'DODGE_RECOVERY'
            state.combatStateStartedAt = now
        end

    elseif state.combatState == 'DODGE_RECOVERY' then
        local elapsed = now - state.combatStateStartedAt
            - dodgeDef.startup
            - dodgeDef.iframeWindow
        if elapsed >= dodgeDef.recovery then
            state.combatState = 'IDLE'
            state.combatStateStartedAt = now
            state.dodgeStartedAt = nil
        end

    elseif state.combatState == 'STAGGERED' then
        local staggerDuration = grammar.maxPosture -- placeholder
        if now - state.combatStateStartedAt >= 0.8 then
            state.combatState = 'IDLE'
            state.combatStateStartedAt = now
        end
    end
end

--------------------------------------------------------------------------------
-- COMBAT TAG
--------------------------------------------------------------------------------

function CombatRefereeService.tag(sourceId: string, targetId: string)
    local sourceState = characterStates[sourceId]
    local targetState = characterStates[targetId]
    local now = os.clock()

    if sourceState then
        sourceState.isTagged = true
        sourceState.lastTaggedAt = now
    end
    if targetState then
        targetState.isTagged = true
        targetState.lastTaggedAt = now
    end
end

--------------------------------------------------------------------------------
-- BROADCAST
--------------------------------------------------------------------------------

function CombatRefereeService.broadcastResolve(
    correlationId: string,
    sourceId: string,
    targetId: string?,
    actionId: string,
    outcome: OutcomeV1,
    grammar: ResourceConfigV1
)
    local resolve: CombatResolveV1 = {
        sequenceNumber = sequenceCounter,
        serverTimestamp = os.clock(),
        correlationId = correlationId,
        sourceId = sourceId,
        targetId = targetId,
        actionId = actionId,
        outcome = outcome,
        provisional = false,
        damageDealt = if outcome == 'hit' then 12 else nil,
        postureDamageDealt = if outcome == 'hit' then 14 else nil,
        defenderStaggered = outcome == 'stagger',
        defenderGuardBroken = outcome == 'guard_break',
        hitstop = if outcome == 'hit' then 0.05 else if outcome == 'perfect_parried' then 0.1 else nil,
        screenShake = outcome == 'hit',
        parryFlash = outcome == 'parried' or outcome == 'perfect_parried',
    }

    local remote = RemoteRegistry.getRemoteEvent('COMBAT_RESOLVE')
    remote:FireAllClients(resolve)
end

function CombatRefereeService.broadcastStateUpdate()
    local characters: { CombatGrammar.CharacterStateV1 } = {}

    for characterId, state in pairs(characterStates) do
        local model = Workspace:FindFirstChild(characterId)
        if model then
            local root = model:FindFirstChild('HumanoidRootPart')
            local humanoid = model:FindFirstChildOfClass('Humanoid')
            local health = state.health
            local maxHealth = state.maxHealth
            local position = Vector3.zero
            local facingDirection = Vector3.zero

            if humanoid then
                health = humanoid.Health
                maxHealth = humanoid.MaxHealth
            end

            if root and root:IsA('BasePart') then
                position = root.Position
                facingDirection = root.CFrame.LookVector
            end

            table.insert(characters, {
                characterId = characterId,
                combatState = state.combatState,
                movementState = 'IDLE', -- TODO: lấy từ server locomotion
                health = health,
                maxHealth = maxHealth,
                posture = state.posture,
                maxPosture = state.maxPosture,
                stamina = state.stamina,
                maxStamina = state.maxStamina,
                position = position,
                facingDirection = facingDirection,
            })
        end
    end

    local remote = RemoteRegistry.getRemoteEvent('COMBAT_STATE_UPDATE')
    remote:FireAllClients({
        characters = characters,
    })
end

return CombatRefereeService
