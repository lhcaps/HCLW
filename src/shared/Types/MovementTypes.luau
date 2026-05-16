--[[
    Shared movement, dodge, traversal, and governance types aligned to Movement V2.
]]

export type LocomotionState =
    'idle'
    | 'walk'
    | 'sprint'
    | 'strafe'
    | 'crouch'
    | 'jumpSquat'
    | 'airborne'
    | 'airDash'
    | 'landRecovery'
    | 'slide'
    | 'stunned'

export type DodgeState = 'idle' | 'startup' | 'iframe' | 'travel' | 'recovery' | 'cooldown'

export type TraversalType = 'parkour' | 'glide'

export type MovementRejectionReason =
    'none'
    | 'no_state'
    | 'illegal_transition'
    | 'illegal_source_state'
    | 'insufficient_stamina'
    | 'sprint_guard_failed'
    | 'cooldown'
    | 'rate_limited'
    | 'cancel_blocked_attack_active'
    | 'cancel_blocked_guard_break'
    | 'cancel_blocked_hard_stun'
    | 'cancel_blocked_dodge_recovery'
    | 'cancel_blocked_dodge_cooldown'
    | 'cancel_breaks_commitment'
    | 'cancel_illegal_path'
    | 'cancel_token_spent'
    | 'traversal_locked_by_combat_tag'
    | 'traversal_penalized'

export type CombatTagHudState = {
    isTagged: boolean,
    secondsRemaining: number,
    trackedOpponents: { string },
    postureRecoveryMultiplier: number,
    traversalLocked: boolean,
}

export type CharacterLocomotionState = {
    characterId: string,
    playerId: string,
    state: LocomotionState,
    stateStartTime: number,
    lastTransitionAt: number,
    lastTransitionReason: string?,
    lastRejectedReason: string?,
    lastRejectedAt: number?,
    isSprinting: boolean,
    sprintStartTime: number?,
    landRecoveryDuration: number?,
    slideDuration: number?,
    slideDirection: Vector3?,
    airDashDirection: Vector3?,
    airDashCharges: number?,
    isCrouching: boolean?,
    isHidden: boolean?,
    isStrafeLocked: boolean,
    strafeDirection: Vector3?,
    isCombatTagged: boolean?,
}

export type LocomotionInputType =
    'walk_on'
    | 'walk_off'
    | 'sprint_on'
    | 'sprint_off'
    | 'strafe_on'
    | 'strafe_off'
    | 'crouch_on'
    | 'crouch_off'
    | 'jump'
    | 'airborne'
    | 'air_dash'
    | 'landed'
    | 'slide'
    | 'traversal_parkour'
    | 'traversal_glide'

export type LocomotionInput = {
    playerId: string,
    sequenceNumber: number,
    clientTimestamp: number,
    inputType: LocomotionInputType,
    movementDirection: Vector3?,
}

export type LocomotionUpdate = {
    sequenceNumber: number,
    serverTimestamp: number,
    accepted: boolean,
    rejectedReason: MovementRejectionReason?,
    state: LocomotionState,
    stamina: number,
    maxStamina: number,
    staminaPercent: number,
    isSprinting: boolean,
    isStrafeLocked: boolean,
    isCrouching: boolean?,
    isHidden: boolean?,
    tempo: number?,
    maxTempo: number?,
    tempoPercent: number?,
    dodgeState: DodgeState,
    cooldownRemaining: number,
    isCombatTagged: boolean?,
    combatTagSecondsRemaining: number?,
    trackedOpponents: { string }?,
    traversalLocked: boolean?,
    traversalReason: string?,
}

export type TransitionResult = {
    valid: boolean,
    reason: MovementRejectionReason?,
    fromState: LocomotionState,
    toState: LocomotionState,
}

export type TraversalDecision = {
    allowed: boolean,
    reason: string?,
    penaltyMultiplier: number,
}

return nil
