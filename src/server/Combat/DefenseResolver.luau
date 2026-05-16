--[[
    DefenseResolver - single authoritative defensive outcome resolver.
]]
-- selene: allow(incorrect_standard_library_use)

local PostureRules

if script then
    PostureRules = require(script.Parent.Parent.Parent.Shared.Combat.PostureRules)
else
    PostureRules = require('../../shared/Combat/PostureRules')
end

local DefenseResolver = {}

export type ResolveContext = {
    correlationId: string?,
    attackerId: string?,
    defenderId: string?,
    maxPosture: number?,
    attackerMaxPosture: number?,
    defenderPosture: number?,
    baseDamage: number,
    blockPressure: number?,
    postureDamage: number?,
    sourceState: string?,
    currentPhase: string?,
    legalPhase: boolean?,
    legalSourceState: boolean?,
    validTarget: boolean?,
    cooldownActive: boolean?,
    parryQuality: 'perfect' | 'normal' | nil,
    blockActive: boolean?,
    dodgeClean: boolean?,
    defenderState: string?,
    timingQuality: string?,
    blockDamageMultiplier: number?,
}

export type ResolveResult = {
    accepted: boolean,
    resolverOutcome: string,
    rejectionReason: string?,
    postureEvent: string?,
    damageDelta: number,
    postureDelta: {
        attacker: number,
        defender: number,
    },
    staggerApplied: boolean,
    guardBreakApplied: boolean,
    logPayload: { [string]: any },
}

local function zeroResult(reason: string?, context: ResolveContext): ResolveResult
    return {
        accepted = false,
        resolverOutcome = 'none',
        rejectionReason = reason,
        postureEvent = nil,
        damageDelta = 0,
        postureDelta = {
            attacker = 0,
            defender = 0,
        },
        staggerApplied = false,
        guardBreakApplied = false,
        logPayload = {
            correlationId = context.correlationId,
            rejectionReason = reason,
            sourceState = context.sourceState,
            currentPhase = context.currentPhase,
        },
    }
end

local function buildOutcome(
    outcome: string,
    postureEvent: string,
    context: ResolveContext,
    damageDelta: number,
    staggerApplied: boolean,
    guardBreakApplied: boolean
): ResolveResult
    local defenderMaxPosture = context.maxPosture or 100
    local attackerMaxPosture = context.attackerMaxPosture or defenderMaxPosture
    local posture =
        PostureRules.resolve(postureEvent :: any, defenderMaxPosture, attackerMaxPosture)

    return {
        accepted = true,
        resolverOutcome = outcome,
        rejectionReason = nil,
        postureEvent = postureEvent,
        damageDelta = damageDelta,
        postureDelta = {
            attacker = posture.attackerDelta,
            defender = posture.defenderDelta,
        },
        staggerApplied = staggerApplied,
        guardBreakApplied = guardBreakApplied,
        logPayload = {
            correlationId = context.correlationId,
            outcome = outcome,
            postureEvent = postureEvent,
            damageDelta = damageDelta,
            postureDelta = {
                attacker = posture.attackerDelta,
                defender = posture.defenderDelta,
            },
            sourceState = context.sourceState,
            currentPhase = context.currentPhase,
            defenderState = context.defenderState,
            timingQuality = context.timingQuality,
        },
    }
end

function DefenseResolver.resolve(context: ResolveContext): ResolveResult
    if context.validTarget == false then
        return zeroResult('invalid_target', context)
    end

    if context.legalSourceState == false then
        return zeroResult('illegal_source_state', context)
    end

    if context.legalPhase == false then
        return zeroResult('wrong_phase', context)
    end

    if context.cooldownActive == true then
        return zeroResult('cooldown', context)
    end

    if not context.maxPosture or context.baseDamage < 0 then
        return zeroResult('invalid_context', context)
    end

    if context.defenderState == 'guardBroken' then
        return buildOutcome('guard_break', 'guard_break', context, context.baseDamage, false, true)
    end

    if context.parryQuality == 'perfect' then
        return buildOutcome('perfect_parry', 'perfect_parry', context, 0, false, false)
    end

    if context.parryQuality == 'normal' then
        return buildOutcome('parry', 'parry', context, 0, false, false)
    end

    if context.dodgeClean then
        return buildOutcome('clean_evade', 'clean_evade', context, 0, false, false)
    end

    local defenderPosture = context.defenderPosture or context.maxPosture

    if context.blockActive then
        local blockPreview =
            PostureRules.resolve('block', context.maxPosture, context.attackerMaxPosture)

        if defenderPosture + blockPreview.defenderDelta <= 0 then
            return buildOutcome(
                'guard_break',
                'guard_break',
                context,
                context.baseDamage,
                false,
                true
            )
        end

        local blockMultiplier = context.blockDamageMultiplier or 0.35
        return buildOutcome(
            'block',
            'block',
            context,
            math.floor(context.baseDamage * blockMultiplier),
            false,
            false
        )
    end

    local hitPreview =
        PostureRules.resolve('hit_taken', context.maxPosture, context.attackerMaxPosture)
    if defenderPosture + hitPreview.defenderDelta <= 0 then
        return buildOutcome('stagger', 'stagger', context, context.baseDamage, true, false)
    end

    return buildOutcome('hit_taken', 'hit_taken', context, context.baseDamage, false, false)
end

return DefenseResolver
