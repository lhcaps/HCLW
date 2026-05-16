--[[
    Authoritative cancel graph.
]]

export type CancelNode =
    'Startup'
    | 'PreCommit'
    | 'Commit'
    | 'Active'
    | 'Recovery'
    | 'LateRecovery'
    | 'ParryRecovery'
    | 'BlockRelease'
    | 'DodgeRecovery'
    | 'GuardBroken'
    | 'Staggered'
    | 'Feint'

local CancelGraph = {}

local ALLOWED: { [CancelNode]: { [string]: boolean } } = {
    Startup = {
        Feint = true,
    },
    PreCommit = {
        Feint = true,
    },
    Recovery = {
        Dodge = true,
    },
    LateRecovery = {
        Dodge = true,
    },
    ParryRecovery = {
        Dodge = true,
    },
    BlockRelease = {
        Dodge = true,
    },
    Feint = {
        Dodge = true,
    },
}

function CancelGraph.isAllowed(fromState: CancelNode, toState: string): boolean
    local transitions = ALLOWED[fromState]
    return transitions ~= nil and transitions[toState] == true
end

function CancelGraph.getRejectedReason(fromState: CancelNode, toState: string): string
    if CancelGraph.isAllowed(fromState, toState) then
        return 'allowed'
    end

    if fromState == 'Commit' or fromState == 'Active' then
        return 'cancel_breaks_commitment'
    end

    if fromState == 'DodgeRecovery' then
        return 'cancel_blocked_dodge_recovery'
    end

    if fromState == 'GuardBroken' then
        return 'cancel_blocked_guard_break'
    end

    if fromState == 'Staggered' then
        return 'cancel_blocked_hard_stun'
    end

    return 'cancel_illegal_path'
end

return CancelGraph
