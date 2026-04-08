--[[
    Combat networking types.
    All typed payloads for client <-> server combat communication.
    Server authoritative: server validates all inputs.
]]

export type CombatInputType = 'attack' | 'parry' | 'dodge' | 'heavy_attack' | 'dodge_cancel'

-- Client sends this for every combat action
export type CombatInput = {
    -- Identity
    playerId: string,

    -- Sequence for reconciliation
    sequenceNumber: number,

    -- Timestamp from client (for latency compensation)
    clientTimestamp: number,

    -- Input type
    inputType: CombatInputType,

    -- Attack inputs
    attackIndex: number?,
    comboStep: number?,

    -- Parry inputs
    parryDirection: 'left' | 'right' | 'high' | 'low'?,

    -- Dodge inputs
    dodgeDirection: 'forward' | 'backward' | 'left' | 'right'?,

    -- Target
    targetId: string?,

    -- Cancel context: if inputType == 'dodge_cancel'
    cancelSource: 'attack' | 'parry' | 'block'?,
}

-- Server response after processing input
export type CombatInputResult = {
    -- Echo back for reconciliation
    sequenceNumber: number,
    clientTimestamp: number,

    -- Server timestamp when processed
    serverTimestamp: number,

    -- Result
    accepted: boolean,
    rejectedReason: string?,

    -- Outcome (server authoritative)
    outcome: CombatOutcome,

    -- Effects (for VFX/SFX triggers)
    effects: { CombatEffect },
}

export type CombatOutcome =
    | 'none'
    | 'hit'
    | 'parried'
    | 'blocked'
    | 'dodged'
    | 'missed'
    | 'staggered'
    | 'cancel_dodged'

export type CombatEffect = {
    type: 'screen_shake'
        | 'hit_stop'
        | 'parry_flash'
        | 'stagger'
        | 'invuln_flash'
        | 'cancel_rejected'
        | 'cancel_accepted',
    intensity: number,
    durationSeconds: number,
}

-- Rejection reasons for dodge cancel
export type DodgeCancelRejectionReason =
    | 'cancel_blocked_attack_active'
    | 'cancel_blocked_guard_break'
    | 'cancel_blocked_hard_stun'
    | 'cancel_blocked_dodge_recovery'
    | 'cancel_blocked_dodge_cooldown'
    | 'cancel_insufficient_stamina'
    | 'cancel_recovery_not_open'
    | 'cancel_weapon_forbids'
    | 'cancel_no_attack_to_cancel'

-- Server -> Client: Game state updates
export type CombatStateUpdate = {
    -- Who this update is for
    playerId: string,

    -- Current combat state snapshot
    characters: { CharacterCombatState },

    -- Events that happened since last update
    events: { CombatEvent },
}

export type CharacterCombatState = {
    characterId: string,
    health: number,
    maxHealth: number,
    posture: number,
    maxPosture: number,
    isStaggered: boolean,
    isParrying: boolean,
    isDodging: boolean,
    position: Vector3,
    facingDirection: Vector3,
}

export type CombatEvent = {
    eventType: 'damage_dealt' | 'damage_taken' | 'parry_landed' | 'parry_received' | 'dodge_used',
    timestamp: number,
    sourceId: string,
    targetId: string,
    data: { [string]: any },
}

-- Rate limit tracking (server-side only, not networked)
export type RateLimitEntry = {
    lastInputTime: number,
    inputCount: number,
    firstInputTime: number,
}

-- Input validation result
export type InputValidationResult = {
    valid: boolean,
    reason: string?,
}

return nil
