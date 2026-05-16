--[[
    MovementConfig - grounded locomotion, dodge, and traversal governance.
    All timing in seconds.
]]

export type DodgeData = {
    startup: number,
    feintStartup: number,
    iFrameWindow: number,
    travel: number,
    recovery: number,
    cooldown: number,
    staminaCost: number,
    staminaCostHeavy: number,
    recoveryCancelOpenPercent: number,
    parryRecoveryCancelOpenPercent: number,
    blockReleaseCancelWindow: number,
    feintFollowWindow: number,
    distance: number,
    height: number,
    momentumCarry: number,
    rateLimitWindow: number,
    maxAttemptsPerWindow: number,
    cancelTokenMax: number,
    cancelTokenRegenDelay: number,
}

export type AirDashData = {
    duration: number,
    speed: number,
    staminaCost: number,
    availablePerAirborne: number,
    momentumCarry: number,
}

export type SlideData = {
    duration: number,
    speed: number,
    staminaCost: number,
    launchVelocity: number,
    jumpForwardVelocity: number,
    jumpVerticalVelocity: number,
    momentumCarry: number,
    jumpMomentumCarry: number,
}

export type TraversalGovernanceData = {
    hardLockWhenTagged: boolean,
    penaltyMultiplierWhenTagged: number,
    parkourPenaltyMultiplier: number,
    glidePenaltyMultiplier: number,
}

export type MovementConfig = {
    dodge: DodgeData,
    airDash: AirDashData,
    slide: SlideData,
    traversal: TraversalGovernanceData,
    walkSpeed: number,
    sprintSpeed: number,
    crouchSpeed: number,
    strafeSpeed: number,
    jumpSquatDuration: number,
    airborneGraceDuration: number,
    sprintStaminaCostPerSecond: number,
    sprintMinStaminaPercent: number,
    landRecoveryDuration: number,
}

local MovementConfig: MovementConfig = {
    dodge = {
        startup = 0.045,
        feintStartup = 0.02,
        iFrameWindow = 0.13,
        travel = 0.22,
        recovery = 0.17,
        cooldown = 0.44,
        staminaCost = 18,
        staminaCostHeavy = 24,
        recoveryCancelOpenPercent = 0.40,
        parryRecoveryCancelOpenPercent = 0.50,
        blockReleaseCancelWindow = 0.12,
        feintFollowWindow = 0.14,
        distance = 7,
        height = 0,
        momentumCarry = 1.08,
        rateLimitWindow = 1.0,
        maxAttemptsPerWindow = 3,
        cancelTokenMax = 1,
        cancelTokenRegenDelay = 0.45,
    },
    airDash = {
        duration = 0.20,
        speed = 36,
        staminaCost = 16,
        availablePerAirborne = 1,
        momentumCarry = 1.10,
    },
    slide = {
        duration = 0.48,
        speed = 20,
        staminaCost = 14,
        launchVelocity = 26,
        jumpForwardVelocity = 28,
        jumpVerticalVelocity = 34,
        momentumCarry = 1.15,
        jumpMomentumCarry = 1.10,
    },
    traversal = {
        hardLockWhenTagged = true,
        penaltyMultiplierWhenTagged = 2.5,
        parkourPenaltyMultiplier = 2.0,
        glidePenaltyMultiplier = 3.0,
    },
    walkSpeed = 16,
    sprintSpeed = 22,
    crouchSpeed = 10,
    strafeSpeed = 12,
    jumpSquatDuration = 0.08,
    airborneGraceDuration = 0.04,
    sprintStaminaCostPerSecond = 8,
    sprintMinStaminaPercent = 0.20,
    landRecoveryDuration = 0.15,
}

return MovementConfig
