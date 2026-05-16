--[[
    CombatGrammar — Nguồn sự thật về mặt định nghĩa, không phải runtime.
    Mọi timing, enum, state, outcome nằm ở đây.
    Client và server cùng đọc một bộ định nghĩa này.

    V1 chỉ giữ 12 combat state phẳng, đủ cho playable core.
]]

--------------------------------------------------------------------------------
-- 1. COMBAT STATE
--------------------------------------------------------------------------------

export type CombatStateV1 =
    'IDLE'
    | 'ATTACK_WINDUP'
    | 'ATTACK_ACTIVE'
    | 'ATTACK_RECOVERY'
    | 'PARRY_STARTUP'
    | 'PARRY_ACTIVE'
    | 'PARRY_RECOVERY'
    | 'DODGE_STARTUP'
    | 'DODGE_IFRAME'
    | 'DODGE_RECOVERY'
    | 'STAGGERED'
    | 'STUNNED'

-- Movement state đi kèm combat
export type MovementStateV1 =
    'IDLE'
    | 'WALK'
    | 'SPRINT'
    | 'STRAFE'
    | 'JUMP_SQUAT'
    | 'AIRBORNE'
    | 'DODGE'
    | 'LAND_RECOVERY'

--------------------------------------------------------------------------------
-- 2. OUTCOME — kết quả phán quyết từ server
--------------------------------------------------------------------------------

export type OutcomeV1 =
    'none'
    | 'hit'
    | 'miss'
    | 'parried'
    | 'perfect_parried'
    | 'blocked'
    | 'dodged'
    | 'guard_break'
    | 'stagger'

--------------------------------------------------------------------------------
-- 3. INPUT TYPE — V1 chỉ 3 action cốt lõi
--------------------------------------------------------------------------------

export type InputTypeV1 =
    'attack'
    | 'parry'
    | 'dodge'

--------------------------------------------------------------------------------
-- 4. HITBOX — data-driven hitbox definition
--------------------------------------------------------------------------------

export type HitboxShape = 'sphere' | 'blade_sweep' | 'cone' | 'box'

export type HitboxV1 = {
    shape: HitboxShape,
    range: number,       -- studs
    radius: number?,     -- sphere/cone radius
    halfWidth: number?,  -- box half-width
    halfHeight: number?, -- box half-height
    arcDegrees: number?, -- cone arc angle
}

--------------------------------------------------------------------------------
-- 5. ACTION DEFINITION — trung tâm của kiến trúc V1
--------------------------------------------------------------------------------

export type ActionDefV1 = {
    id: string,
    weaponId: string,
    inputType: InputTypeV1,

    -- Phase timing (seconds)
    startup: number,
    active: number,
    recovery: number,

    -- Hitbox trong active frame
    hitbox: HitboxV1,

    -- Resource cost
    staminaCost: number,
    postureDamage: number,
    damage: number,

    -- Chain
    canChain: boolean,
    nextActionId: string?,

    -- Feel
    hitstop: number,       -- seconds
    moveImpulse: number,   -- studs/s forward push
}

--------------------------------------------------------------------------------
-- 6. PARRY DEFINITION — timing cho parry
--------------------------------------------------------------------------------

export type ParryDefV1 = {
    startup: number,     -- 0.08s
    activeWindow: number, -- 0.12s
    recovery: number,     -- 0.15s
    perfectWindowRatio: number, -- 0.35 (前35%窗口是perfect)
}

--------------------------------------------------------------------------------
-- 7. DODGE DEFINITION — timing cho dodge
--------------------------------------------------------------------------------

export type DodgeDefV1 = {
    startup: number,     -- 0.05s
    iframeWindow: number, -- 0.12s
    travel: number,       -- 0.18s
    recovery: number,     -- 0.18s
    cooldown: number,     -- 0.50s
    staminaCost: number, -- 20
}

--------------------------------------------------------------------------------
-- 8. POSTURE / STAMINA
--------------------------------------------------------------------------------

export type ResourceConfigV1 = {
    maxPosture: number,
    postureRegenPerSec: number,
    postureRecoveryDelay: number,

    maxStamina: number,
    staminaRegenPerSec: number,
    staminaRecoveryDelay: number,
}

--------------------------------------------------------------------------------
-- 9. POSTURE OUTCOME MATRIX
--------------------------------------------------------------------------------

export type PostureOutcomeDelta = {
    defenderDelta: number,
    attackerDelta: number,
    lockDuration: number,
}

export type PostureMatrixV1 = {
    [string]: PostureOutcomeDelta,
}

--------------------------------------------------------------------------------
-- 10. TIME SYNC
--------------------------------------------------------------------------------

-- Client dùng Workspace:GetServerTimeNow() để lấy xấp xỉ server time
-- Gửi kèm trong mọi intent để server so timestamp

export type TimeSyncV1 = {
    clientSendTime: number,
    serverRecvTime: number?,
    roundTripEstimate: number?,
}

--------------------------------------------------------------------------------
-- 11. PROTOCOL V1 — 3 bước: Intent → Candidate → Resolve
--------------------------------------------------------------------------------

-- Client gửi khi bấm attack/parry/dodge
export type CombatIntentV1 = {
    playerId: string,
    inputType: InputTypeV1,
    sequenceNumber: number,
    clientSendTime: number,
    comboStep: number?,
    dodgeDirection: 'forward' | 'backward' | 'left' | 'right'?,
    targetId: string?,
}

-- Client gửi khi hitcast trúng trong ATTACK_ACTIVE
export type HitCandidateV1 = {
    playerId: string,
    sequenceNumber: number,
    targetId: string,
    serverTimeOfHit: number, -- dùng GetServerTimeNow() tại thời điểm hit
    actionId: string,
    hitboxOffset: Vector3?,
}

-- Server phán quyết và replicate về tất cả client
export type CombatResolveV1 = {
    sequenceNumber: number,
    serverTimestamp: number,
    correlationId: string,

    sourceId: string,
    targetId: string?,
    actionId: string,

    -- Phán quyết
    outcome: OutcomeV1,
    provisional: boolean, -- true nếu client gửi, chưa confirmed

    -- Resource delta
    damageDealt: number?,
    postureDamageDealt: number?,

    -- State result
    defenderStaggered: boolean?,
    defenderGuardBroken: boolean?,

    -- Feedback
    hitstop: number?,
    screenShake: boolean?,
    parryFlash: boolean?,
}

--------------------------------------------------------------------------------
-- 12. CHARACTER STATE — replicated state cho UI
--------------------------------------------------------------------------------

export type CharacterStateV1 = {
    characterId: string,
    combatState: CombatStateV1,
    movementState: MovementStateV1,
    health: number,
    maxHealth: number,
    posture: number,
    maxPosture: number,
    stamina: number,
    maxStamina: number,
    position: Vector3,
    facingDirection: Vector3,
}

--------------------------------------------------------------------------------
-- 13. REJECTION REASON — V1 chỉ cần vài reason cơ bản
--------------------------------------------------------------------------------

export type RejectionV1 =
    'none'
    | 'rate_limited'
    | 'no_character'
    | 'wrong_state'
    | 'insufficient_stamina'
    | 'cooldown'
    | 'out_of_range'

--------------------------------------------------------------------------------
-- 14. VALIDATION GATES — server check gọn
--------------------------------------------------------------------------------

export type ValidationGatesV1 = {
    stateValid: boolean,
    cooldownValid: boolean,
    rangeValid: boolean,
    phaseValid: boolean,
    staminaValid: boolean,
}

--------------------------------------------------------------------------------
-- 15. DEBUG PACKET — cho debug overlay
--------------------------------------------------------------------------------

export type DebugPacketV1 = {
    characterId: string,
    combatState: CombatStateV1,
    movementState: MovementStateV1,
    actionId: string?,
    phaseProgress: number?,  -- 0-1

    -- Combat windows
    parryWindowOpen: boolean,
    parryWindowProgress: number?,
    inParryStartup: boolean,
    inParryRecovery: boolean,

    dodgeIframeActive: boolean,
    dodgePhaseProgress: number?,

    -- Resolve
    lastOutcome: OutcomeV1?,
    lastServerTimestamp: number?,

    -- Network
    ping: number?,
    serverTimeDelta: number?,

    -- Resources
    posture: number,
    maxPosture: number,
    stamina: number,
    maxStamina: number,
    health: number,
    maxHealth: number,
}

--------------------------------------------------------------------------------
-- GRAMMAR API
--------------------------------------------------------------------------------

local CombatGrammar = {}

--------------------------------------------------------------------------------
-- SWORD V1 DEFINITIONS
--------------------------------------------------------------------------------

local SWORD_LIGHT_1: ActionDefV1 = {
    id = 'sword_light_1',
    weaponId = 'sword',
    inputType = 'attack',
    startup = 0.14,
    active = 0.10,
    recovery = 0.22,
    hitbox = {
        shape = 'blade_sweep',
        range = 6.5,
        radius = 2.2,
    },
    staminaCost = 10,
    postureDamage = 14,
    damage = 12,
    canChain = true,
    nextActionId = 'sword_light_2',
    hitstop = 0.05,
    moveImpulse = 2.5,
}

local SWORD_LIGHT_2: ActionDefV1 = {
    id = 'sword_light_2',
    weaponId = 'sword',
    inputType = 'attack',
    startup = 0.12,
    active = 0.10,
    recovery = 0.20,
    hitbox = {
        shape = 'blade_sweep',
        range = 6.5,
        radius = 2.2,
    },
    staminaCost = 11,
    postureDamage = 15,
    damage = 14,
    canChain = false,
    nextActionId = nil,
    hitstop = 0.06,
    moveImpulse = 2.8,
}

local SWORD_ACTIONS: { [string]: ActionDefV1 } = {
    [SWORD_LIGHT_1.id] = SWORD_LIGHT_1,
    [SWORD_LIGHT_2.id] = SWORD_LIGHT_2,
}

--------------------------------------------------------------------------------
-- CONFIG VALUES
--------------------------------------------------------------------------------

local PARRY_DEF: ParryDefV1 = {
    startup = 0.08,
    activeWindow = 0.12,
    recovery = 0.15,
    perfectWindowRatio = 0.35,
}

local DODGE_DEF: DodgeDefV1 = {
    startup = 0.05,
    iframeWindow = 0.12,
    travel = 0.18,
    recovery = 0.18,
    cooldown = 0.50,
    staminaCost = 20,
}

local RESOURCE_CONFIG: ResourceConfigV1 = {
    maxPosture = 120,
    postureRegenPerSec = 18,
    postureRecoveryDelay = 0.8,

    maxStamina = 100,
    staminaRegenPerSec = 15,
    staminaRecoveryDelay = 1.2,
}

local POSTURE_MATRIX: PostureMatrixV1 = {
    perfect_parried = { defenderDelta = 24, attackerDelta = -22, lockDuration = 0.2 },
    parried        = { defenderDelta = 14, attackerDelta = -14, lockDuration = 0.15 },
    blocked        = { defenderDelta = -12, attackerDelta = -2,  lockDuration = 0.3  },
    dodged         = { defenderDelta = 8,   attackerDelta = 0,   lockDuration = 0    },
    hit            = { defenderDelta = -18, attackerDelta = 0,   lockDuration = 0.45 },
    stagger        = { defenderDelta = -100,attackerDelta = 0,   lockDuration = 0.8  },
    guard_break    = { defenderDelta = -100,attackerDelta = 0,   lockDuration = 1.2  },
}

--------------------------------------------------------------------------------
-- PUBLIC API
--------------------------------------------------------------------------------

function CombatGrammar.getAction(id: string): ActionDefV1?
    return SWORD_ACTIONS[id]
end

function CombatGrammar.getAllActions(): { ActionDefV1 }
    local actions: { ActionDefV1 } = {}
    for _, action in pairs(SWORD_ACTIONS) do
        table.insert(actions, action)
    end
    return actions
end

function CombatGrammar.getParryDef(): ParryDefV1
    return PARRY_DEF
end

function CombatGrammar.getDodgeDef(): DodgeDefV1
    return DODGE_DEF
end

function CombatGrammar.getResourceConfig(): ResourceConfigV1
    return RESOURCE_CONFIG
end

function CombatGrammar.getPostureMatrix(): PostureMatrixV1
    return POSTURE_MATRIX
end

function CombatGrammar.getPostureDelta(outcome: OutcomeV1): PostureOutcomeDelta?
    return POSTURE_MATRIX[outcome]
end

-- Tính tổng duration của 1 action
function CombatGrammar.getActionTotalDuration(actionId: string): number
    local action = SWORD_ACTIONS[actionId]
    if not action then
        return 0
    end
    return action.startup + action.active + action.recovery
end

-- Kiểm tra action có chain được không
function CombatGrammar.canChain(fromActionId: string): boolean
    local action = SWORD_ACTIONS[fromActionId]
    return action ~= nil and action.canChain == true
end

-- Lấy next action trong combo
function CombatGrammar.getNextAction(currentActionId: string): ActionDefV1?
    local action = SWORD_ACTIONS[currentActionId]
    if not action or not action.nextActionId then
        return nil
    end
    return SWORD_ACTIONS[action.nextActionId]
end

-- Parity time cho parry/perfect parry
function CombatGrammar.getParryPerfectWindow(): number
    return PARRY_DEF.startup + PARRY_DEF.activeWindow * PARRY_DEF.perfectWindowRatio
end

-- CombatState helper — đây có phải trạng thái "đang hành động" không
function CombatGrammar.isInCombatAction(state: CombatStateV1): boolean
    return state == 'ATTACK_WINDUP'
        or state == 'ATTACK_ACTIVE'
        or state == 'ATTACK_RECOVERY'
        or state == 'PARRY_STARTUP'
        or state == 'PARRY_ACTIVE'
        or state == 'PARRY_RECOVERY'
        or state == 'DODGE_STARTUP'
        or state == 'DODGE_IFRAME'
        or state == 'DODGE_RECOVERY'
end

function CombatGrammar.isParryWindow(state: CombatStateV1): boolean
    return state == 'PARRY_ACTIVE'
end

function CombatGrammar.isDodgeIframe(state: CombatStateV1): boolean
    return state == 'DODGE_IFRAME'
end

function CombatGrammar.isStunned(state: CombatStateV1): boolean
    return state == 'STAGGERED' or state == 'STUNNED'
end

return CombatGrammar
