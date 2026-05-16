--[[
    Combat networking and simulation types aligned to the blueprint.
]]

export type CombatInputType =
    'attack'
    | 'heavy_attack'
    | 'air_attack'
    | 'downslam'
    | 'interact'
    | 'carry_body'
    | 'grip_body'
    | 'vent'
    | 'parry'
    | 'dodge'
    | 'dodge_cancel'
    | 'feint'
    | 'block'
    | 'block_on'
    | 'block_off'

export type CombatPhase =
    'neutral'
    | 'startup'
    | 'preCommit'
    | 'commit'
    | 'active'
    | 'recovery'
    | 'lateRecovery'
    | 'exit'

export type CancelSource = 'attack' | 'parry' | 'block' | 'feint'

export type ResolverOutcome =
    'none'
    | 'perfect_parry'
    | 'parry'
    | 'block'
    | 'clean_evade'
    | 'hit_taken'
    | 'guard_break'
    | 'stagger'

export type RejectionReason =
    'none'
    | 'rate_limited'
    | 'input_timeout'
    | 'no_character'
    | 'no_target'
    | 'unknown_move'
    | 'wrong_phase'
    | 'illegal_source_state'
    | 'invalid_target'
    | 'invalid_context'
    | 'cooldown'
    | 'feint_lockout'
    | 'feint_illegal_phase'
    | 'feint_illegal_window'
    | 'feint_no_move'
    | 'feint_insufficient_stamina'
    | 'move_queued'
    | 'cancel_breaks_commitment'
    | 'cancel_illegal_path'
    | 'cancel_blocked_attack_active'
    | 'cancel_blocked_guard_break'
    | 'cancel_blocked_hard_stun'
    | 'cancel_blocked_dodge_recovery'
    | 'cancel_blocked_dodge_cooldown'
    | 'cancel_insufficient_stamina'
    | 'cancel_token_spent'
    | 'insufficient_stamina'
    | 'unknown_input'
    | 'doctrine_violation'
    | 'move_tag_denied'
    | 'no_interaction_target'
    | 'invalid_body_state'
    | 'body_busy'
    | 'insufficient_tempo'
    | 'airborne_required'

export type DefenseState = 'neutral' | 'parry' | 'block' | 'dodge' | 'staggered' | 'guardBroken'

export type CombatInput = {
    playerId: string,
    sequenceNumber: number,
    clientTimestamp: number,
    inputType: CombatInputType,
    attackIndex: number?,
    comboStep: number?,
    parryDirection: 'left' | 'right' | 'high' | 'low'?,
    dodgeDirection: 'forward' | 'backward' | 'left' | 'right'?,
    targetId: string?,
    cancelSource: CancelSource?,
    actionId: string?,
    phaseHint: CombatPhase?,
    clientCorrelationId: string?,
}

export type CombatEffect = {
    type: 'screen_shake'
        | 'hit_stop'
        | 'parry_flash'
        | 'stagger'
        | 'invuln_flash'
        | 'cancel_rejected'
        | 'cancel_accepted'
        | 'guard_break'
        | 'combat_tag_refresh',
    intensity: number,
    durationSeconds: number,
}

export type PostureDelta = {
    attacker: number,
    defender: number,
}

export type TraceSummary = {
    sequenceNumber: number,
    clientTimestamp: number,
    serverTimestamp: number,
    correlationId: string,
    rejectionReason: string?,
    markerId: string?,
}

export type CombatInputResult = {
    sequenceNumber: number,
    clientTimestamp: number,
    serverTimestamp: number,
    accepted: boolean,
    rejectedReason: RejectionReason?,
    outcome: string,
    resolverOutcome: ResolverOutcome?,
    correlationId: string?,
    resultingPhase: CombatPhase?,
    sourceState: CombatPhase?,
    markerId: string?,
    postureDelta: PostureDelta?,
    damageDelta: number?,
    guardBreakApplied: boolean?,
    staggerApplied: boolean?,
    effects: { CombatEffect },
    traceSummary: TraceSummary?,
}

export type CombatStateUpdate = {
    playerId: string,
    characters: { CharacterCombatState },
    events: { CombatEvent },
}

export type CharacterCombatState = {
    characterId: string,
    health: number,
    maxHealth: number,
    posture: number,
    maxPosture: number,
    combatPhase: CombatPhase?,
    defenseState: DefenseState?,
    isStaggered: boolean,
    isParrying: boolean,
    isDodging: boolean,
    isTagged: boolean?,
    position: Vector3,
    facingDirection: Vector3,
}

export type CombatEvent = {
    eventType: string,
    timestamp: number,
    correlationId: string?,
    sourceId: string,
    targetId: string,
    data: { [string]: any },
}

export type RateLimitEntry = {
    lastInputTime: number,
    inputCount: number,
    firstInputTime: number,
    anomalyScore: number?,
}

export type InputValidationResult = {
    valid: boolean,
    reason: string?,
    correlationId: string?,
}

return nil
