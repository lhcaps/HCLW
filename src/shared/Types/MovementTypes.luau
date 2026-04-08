--[[
    MovementTypes - Locomotion and movement system types.
    All shared types for locomotion state machine and movement networking.
]]

export type LocomotionState =
    | 'idle'
    | 'walk'
    | 'sprint'
    | 'strafe'
    | 'dodgeStartup'
    | 'dodgeIFrame'
    | 'dodgeTravel'
    | 'dodgeRecovery'
    | 'landRecovery'
    | 'stunned'

export type CharacterLocomotionState = {
    characterId: string,
    playerId: string,
    state: LocomotionState,
    stateStartTime: number,
    -- sprint
    isSprinting: boolean,
    sprintStartTime: number?,
    -- land recovery
    landRecoveryDuration: number?,
    -- strafe
    isStrafeLocked: boolean,
    strafeDirection: Vector3?,
}

export type LocomotionInputType = 'sprint_on' | 'sprint_off' | 'strafe_on' | 'strafe_off'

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
    rejectedReason: string?,
    state: LocomotionState,
    stamina: number,
    maxStamina: number,
    staminaPercent: number,
    isSprinting: boolean,
    isStrafeLocked: boolean,
    dodgeState: string,
    cooldownRemaining: number,
}

export type TransitionResult = {
    valid: boolean,
    reason: string?,
    fromState: LocomotionState,
    toState: LocomotionState,
}

export type TransitionRule = {
    from: LocomotionState,
    to: LocomotionState,
    guard: ((state: CharacterLocomotionState) -> boolean)?,
    reason: string?,
}

return nil
