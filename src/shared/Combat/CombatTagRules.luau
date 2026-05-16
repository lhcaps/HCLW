--[[
    Shared CombatTag lifecycle and traversal governance rules.
]]

export type CombatTagState = {
    enteredAt: number,
    expiresAt: number,
    lastRefreshAt: number,
    sourceCharacterId: string,
    opponentCharacterIds: { string },
    refreshCount: number,
}

export type CombatTagHudState = {
    isTagged: boolean,
    secondsRemaining: number,
    trackedOpponents: { string },
    postureRecoveryMultiplier: number,
    traversalLocked: boolean,
}

export type TraversalDecision = {
    allowed: boolean,
    reason: string?,
    penaltyMultiplier: number,
}

local CombatTagRules = {
    baseDuration = 8,
    postureRecoveryPenalty = 0.35,
    traversalHardLock = true,
    traversalPenaltyMultiplier = 2.5,
}

function CombatTagRules.create(
    now: number,
    sourceCharacterId: string,
    opponentCharacterId: string
): CombatTagState
    return {
        enteredAt = now,
        expiresAt = now + CombatTagRules.baseDuration,
        lastRefreshAt = now,
        sourceCharacterId = sourceCharacterId,
        opponentCharacterIds = { opponentCharacterId },
        refreshCount = 1,
    }
end

function CombatTagRules.refresh(
    state: CombatTagState,
    now: number,
    opponentCharacterId: string
): CombatTagState
    state.lastRefreshAt = now
    state.expiresAt = now + CombatTagRules.baseDuration
    state.refreshCount += 1

    local exists = false
    for _, value in ipairs(state.opponentCharacterIds) do
        if value == opponentCharacterId then
            exists = true
            break
        end
    end

    if not exists then
        table.insert(state.opponentCharacterIds, opponentCharacterId)
    end

    return state
end

function CombatTagRules.isTagged(state: CombatTagState?, now: number): boolean
    return state ~= nil and now < state.expiresAt
end

function CombatTagRules.secondsRemaining(state: CombatTagState?, now: number): number
    if not state then
        return 0
    end
    return math.max(0, state.expiresAt - now)
end

function CombatTagRules.getHudState(state: CombatTagState?, now: number): CombatTagHudState
    local tagged = CombatTagRules.isTagged(state, now)
    return {
        isTagged = tagged,
        secondsRemaining = CombatTagRules.secondsRemaining(state, now),
        trackedOpponents = state and state.opponentCharacterIds or {},
        postureRecoveryMultiplier = tagged and CombatTagRules.postureRecoveryPenalty or 1,
        traversalLocked = tagged and CombatTagRules.traversalHardLock or false,
    }
end

function CombatTagRules.canDeployTraversal(
    state: CombatTagState?,
    now: number,
    _traversalType: string
): TraversalDecision
    if CombatTagRules.isTagged(state, now) then
        if CombatTagRules.traversalHardLock then
            return {
                allowed = false,
                reason = 'traversal_locked_by_combat_tag',
                penaltyMultiplier = CombatTagRules.traversalPenaltyMultiplier,
            }
        end
        return {
            allowed = true,
            reason = 'traversal_penalized',
            penaltyMultiplier = CombatTagRules.traversalPenaltyMultiplier,
        }
    end

    return {
        allowed = true,
        reason = nil,
        penaltyMultiplier = 1,
    }
end

return CombatTagRules
