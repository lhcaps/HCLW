--[[
    ClassDoctrine — combat doctrine definitions for Class as Identity, not Inflation.
    Each class defines how a player holds rhythm, applies pressure, and manages risk.
    Move tags drive gameplay identity more than raw stat numbers.
]]

export type DoctrineTag =
    | 'guard_anchor'
    | 'posture_pressure'
    | 'commit_defense'
    | 'tempo_cut'
    | 'riposte'
    | 'clean_evade'
    | 'zone_setup'
    | 'delayed_threat'
    | 'marked_punish'

export type BiasCategory = 'high' | 'mid' | 'low'

export type ClassDoctrineData = {
    id: string,
    doctrineTags: { DoctrineTag },
    preferredMoveTags: { string },
    restrictedMoveTags: { string },
    lockedMoveTags: { string },
    guardEfficiency: number,
    postureStability: number,
    staggerResistance: number,
    dodgeBurden: number,
    recoveryAgility: number,
    weakness: string,
    biasProfile: {
        high: { string },
        mid: { string },
        low: { string },
    },
}

-- Raw data entries only (no methods — keeps the table indexable by string key)
local CLASS_DOCTRINE_DATA: { [string]: ClassDoctrineData } = {
    vanguard = {
        id = 'vanguard',
        doctrineTags = { 'guard_anchor', 'posture_pressure', 'commit_defense' },
        preferredMoveTags = { 'Guard', 'Anchor', 'Break' },
        restrictedMoveTags = { 'Feint', 'Focus', 'Delay' },
        lockedMoveTags = {},
        guardEfficiency = 1.15,
        postureStability = 1.2,
        staggerResistance = 0.85,
        dodgeBurden = 1.2,
        recoveryAgility = 0.85,
        weakness = 'Vulnerable to kite and rhythm disruption. Major whiff commits are punished harder than Duelist.',
        biasProfile = {
            high = { 'guard_efficiency', 'posture_stability', 'stagger_resistance' },
            mid = { 'health', 'block_pressure' },
            low = { 'dodge_economy', 'recovery_agility' },
        },
    },
    duelist = {
        id = 'duelist',
        doctrineTags = { 'tempo_cut', 'riposte', 'clean_evade' },
        preferredMoveTags = { 'Feint', 'Riposte', 'Tempo', 'CleanEvade' },
        restrictedMoveTags = { 'Zone', 'Delay', 'Mark' },
        lockedMoveTags = {},
        guardEfficiency = 0.9,
        postureStability = 0.95,
        staggerResistance = 0.7,
        dodgeBurden = 0.9,
        recoveryAgility = 1.15,
        weakness = 'Loses prolonged pressure wars without tempo resets. Poor discipline burns stamina and rhythm.',
        biasProfile = {
            high = { 'recovery_agility', 'feint_economy', 'clean_evade_conversion' },
            mid = { 'single_target_burst' },
            low = { 'raw_guard_value', 'attrition_durability' },
        },
    },
    arcanist = {
        id = 'arcanist',
        doctrineTags = { 'zone_setup', 'delayed_threat', 'marked_punish' },
        preferredMoveTags = { 'Focus', 'Delay', 'Zone', 'Mark' },
        restrictedMoveTags = { 'Anchor', 'Break', 'Riposte' },
        lockedMoveTags = {},
        guardEfficiency = 0.8,
        postureStability = 0.85,
        staggerResistance = 0.6,
        dodgeBurden = 1.0,
        recoveryAgility = 1.0,
        weakness = 'Gets crushed in close-range scramble. Bad setup costs the entire exchange.',
        biasProfile = {
            high = { 'focus_generation', 'delayed_action_leverage', 'marked_target_punish' },
            mid = { 'tactical_repositioning' },
            low = { 'close_range_stability', 'frontal_guard' },
        },
    },
}

local ClassDoctrine = {}

function ClassDoctrine.get(classId: string): ClassDoctrineData?
    return CLASS_DOCTRINE_DATA[classId]
end

function ClassDoctrine.getStaggerDurationMultiplier(classId: string): number
    local doctrine = CLASS_DOCTRINE_DATA[classId]
    if not doctrine then
        return 1
    end
    return 1 - doctrine.staggerResistance
end

function ClassDoctrine.getPostureStabilityMult(classId: string): number
    local doctrine = CLASS_DOCTRINE_DATA[classId]
    return if doctrine then doctrine.postureStability else 1
end

function ClassDoctrine.getGuardEfficiencyMult(classId: string): number
    local doctrine = CLASS_DOCTRINE_DATA[classId]
    return if doctrine then doctrine.guardEfficiency else 1
end

function ClassDoctrine.getDodgeBurdenMult(classId: string): number
    local doctrine = CLASS_DOCTRINE_DATA[classId]
    return if doctrine then doctrine.dodgeBurden else 1
end

function ClassDoctrine.getRecoveryAgilityMult(classId: string): number
    local doctrine = CLASS_DOCTRINE_DATA[classId]
    return if doctrine then doctrine.recoveryAgility else 1
end

return ClassDoctrine
