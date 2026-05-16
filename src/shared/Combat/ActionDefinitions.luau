--[[
    Data-driven action definitions for Combat V2.
    Supports grounded combo strings, flourish enders, and aerial actions.
]]

local WeaponConfig

if script then
    WeaponConfig = require(script.Parent.Parent.Config.WeaponConfig)
else
    WeaponConfig = require('../../shared/Config/WeaponConfig')
end

export type ActionPhase =
    'neutral'
    | 'startup'
    | 'preCommit'
    | 'commit'
    | 'active'
    | 'recovery'
    | 'lateRecovery'
    | 'exit'

export type ActionInputType = 'attack' | 'heavy_attack' | 'air_attack' | 'downslam'
export type ActionWindowKind = 'feint' | 'dodgeCancel' | 'hit'

export type ActionWindow = {
    openAt: number,
    closeAt: number,
}

export type MoveDefinition = {
    id: string,
    displayName: string,
    weaponId: string,
    inputType: ActionInputType,
    phaseDurations: { [ActionPhase]: number },
    commitPhase: ActionPhase,
    feintable: boolean,
    dodgeCancelable: boolean,
    feintWindow: ActionWindow?,
    dodgeCancelWindow: ActionWindow?,
    hitWindow: ActionWindow,
    staminaCost: number,
    blockPressure: number,
    postureDamage: number,
    damageProfile: {
        light: number,
        heavy: number,
    },
    phaseMarkers: { [ActionPhase]: string },
    tags: { string },
}

local PHASES: { ActionPhase } = {
    'neutral',
    'startup',
    'preCommit',
    'commit',
    'active',
    'recovery',
    'lateRecovery',
    'exit',
}

local REQUIRED_ACTIVE_PHASES: { ActionPhase } = {
    'startup',
    'preCommit',
    'commit',
    'active',
    'recovery',
    'lateRecovery',
    'exit',
}

local COMBO_RESET_WINDOW = 1.15

local CHAIN_IDS: { [string]: { string } } = {
    sword_basic = {
        'light_chain_1',
        'light_chain_2',
        'light_chain_3',
        'light_chain_4',
        'light_flourish',
    },
    axe_basic = {
        'crushing_arc',
        'crushing_arc_2',
        'crushing_arc_3',
        'crushing_flourish',
    },
    sword_heavy = {
        'greatsword_chain_1',
        'greatsword_chain_2',
        'greatsword_flourish',
    },
    fist_basic = {
        'fist_chain_1',
        'fist_chain_2',
        'fist_chain_3',
        'fist_chain_4',
        'fist_flourish',
    },
}

local WEAPON_DEFAULTS: { [string]: { [ActionInputType]: string } } = {
    sword_basic = {
        attack = 'light_chain_1',
        heavy_attack = 'heavy_commit',
        air_attack = 'sword_air_slash',
        downslam = 'sword_downslam',
    },
    axe_basic = {
        attack = 'crushing_arc',
        heavy_attack = 'execution_drop',
        air_attack = 'axe_air_cleave',
        downslam = 'axe_downslam',
    },
    sword_heavy = {
        attack = 'greatsword_chain_1',
        heavy_attack = 'greatsword_critical',
        air_attack = 'greatsword_air_sweep',
        downslam = 'greatsword_downslam',
    },
    fist_basic = {
        attack = 'fist_chain_1',
        heavy_attack = 'fist_critical',
        air_attack = 'fist_air_lunge',
        downslam = 'fist_downslam',
    },
}

local function makePhaseMarkers(prefix: string): { [ActionPhase]: string }
    return {
        neutral = 'neutral',
        startup = string.format('%s_startup', prefix),
        preCommit = string.format('%s_precommit', prefix),
        commit = string.format('%s_commit', prefix),
        active = string.format('%s_active', prefix),
        recovery = string.format('%s_recovery', prefix),
        lateRecovery = string.format('%s_late', prefix),
        exit = string.format('%s_exit', prefix),
    }
end

local function makeMove(args: {
    id: string,
    displayName: string,
    weaponId: string,
    inputType: ActionInputType,
    startup: number,
    preCommit: number,
    commit: number,
    active: number,
    recovery: number,
    lateRecovery: number,
    exitTime: number,
    staminaCost: number,
    blockPressure: number,
    postureDamage: number,
    damage: number,
    heavyDamage: number?,
    hitOpenAt: number?,
    hitCloseAt: number?,
    feintable: boolean?,
    dodgeCancelable: boolean?,
    dodgeOpenAt: number?,
    dodgeCloseAt: number?,
    tags: { string }?,
}): MoveDefinition
    local hitOpenAt = args.hitOpenAt or 0.1
    local hitCloseAt = args.hitCloseAt or 0.85
    local feintable = args.feintable ~= false
    local dodgeCancelable = args.dodgeCancelable ~= false
    local markerPrefix = args.id

    return {
        id = args.id,
        displayName = args.displayName,
        weaponId = args.weaponId,
        inputType = args.inputType,
        phaseDurations = {
            neutral = 0,
            startup = args.startup,
            preCommit = args.preCommit,
            commit = args.commit,
            active = args.active,
            recovery = args.recovery,
            lateRecovery = args.lateRecovery,
            exit = args.exitTime,
        },
        commitPhase = 'commit',
        feintable = feintable,
        dodgeCancelable = dodgeCancelable,
        feintWindow = if feintable
            then {
                openAt = 0,
                closeAt = 1,
            }
            else nil,
        dodgeCancelWindow = if dodgeCancelable
            then {
                openAt = args.dodgeOpenAt or 0.2,
                closeAt = args.dodgeCloseAt or 0.9,
            }
            else nil,
        hitWindow = {
            openAt = hitOpenAt,
            closeAt = hitCloseAt,
        },
        staminaCost = args.staminaCost,
        blockPressure = args.blockPressure,
        postureDamage = args.postureDamage,
        damageProfile = {
            light = args.damage,
            heavy = args.heavyDamage or 0,
        },
        phaseMarkers = makePhaseMarkers(markerPrefix),
        tags = args.tags or {},
    }
end

local WEAPONS: { [string]: { [string]: MoveDefinition } } = {
    sword_basic = {
        light_chain_1 = makeMove({
            id = 'light_chain_1',
            displayName = 'Opening Cut',
            weaponId = 'sword_basic',
            inputType = 'attack',
            startup = 0.10,
            preCommit = 0.05,
            commit = 0.04,
            active = 0.16,
            recovery = 0.12,
            lateRecovery = 0.12,
            exitTime = 0.06,
            staminaCost = 10,
            blockPressure = 10,
            postureDamage = 9,
            damage = 15,
            dodgeOpenAt = 0.15,
            dodgeCloseAt = 0.9,
            tags = { 'starter', 'tempo', 'combo_1' },
        }),
        light_chain_2 = makeMove({
            id = 'light_chain_2',
            displayName = 'Cross Cut',
            weaponId = 'sword_basic',
            inputType = 'attack',
            startup = 0.09,
            preCommit = 0.05,
            commit = 0.04,
            active = 0.16,
            recovery = 0.12,
            lateRecovery = 0.10,
            exitTime = 0.05,
            staminaCost = 11,
            blockPressure = 11,
            postureDamage = 9,
            damage = 16,
            tags = { 'tempo', 'combo_2' },
        }),
        light_chain_3 = makeMove({
            id = 'light_chain_3',
            displayName = 'Inside Slice',
            weaponId = 'sword_basic',
            inputType = 'attack',
            startup = 0.09,
            preCommit = 0.04,
            commit = 0.04,
            active = 0.16,
            recovery = 0.11,
            lateRecovery = 0.10,
            exitTime = 0.05,
            staminaCost = 11,
            blockPressure = 11,
            postureDamage = 10,
            damage = 17,
            tags = { 'tempo', 'combo_3' },
        }),
        light_chain_4 = makeMove({
            id = 'light_chain_4',
            displayName = 'Drawing Riposte',
            weaponId = 'sword_basic',
            inputType = 'attack',
            startup = 0.10,
            preCommit = 0.05,
            commit = 0.05,
            active = 0.17,
            recovery = 0.13,
            lateRecovery = 0.11,
            exitTime = 0.06,
            staminaCost = 12,
            blockPressure = 12,
            postureDamage = 11,
            damage = 19,
            tags = { 'tempo', 'combo_4' },
        }),
        light_flourish = makeMove({
            id = 'light_flourish',
            displayName = 'Tempo Flourish',
            weaponId = 'sword_basic',
            inputType = 'attack',
            startup = 0.14,
            preCommit = 0.06,
            commit = 0.05,
            active = 0.18,
            recovery = 0.18,
            lateRecovery = 0.16,
            exitTime = 0.08,
            staminaCost = 16,
            blockPressure = 18,
            postureDamage = 14,
            damage = 24,
            dodgeCancelable = false,
            tags = { 'flourish', 'tempo', 'combo_5' },
        }),
        heavy_commit = makeMove({
            id = 'heavy_commit',
            displayName = 'Measured Cleave',
            weaponId = 'sword_basic',
            inputType = 'heavy_attack',
            startup = 0.16,
            preCommit = 0.06,
            commit = 0.05,
            active = 0.18,
            recovery = 0.16,
            lateRecovery = 0.14,
            exitTime = 0.08,
            staminaCost = 20,
            blockPressure = 18,
            postureDamage = 16,
            damage = 0,
            heavyDamage = 28,
            dodgeOpenAt = 0.2,
            dodgeCloseAt = 0.88,
            tags = { 'heavy', 'critical' },
        }),
        sword_air_slash = makeMove({
            id = 'sword_air_slash',
            displayName = 'Air Slash',
            weaponId = 'sword_basic',
            inputType = 'air_attack',
            startup = 0.06,
            preCommit = 0.03,
            commit = 0.03,
            active = 0.14,
            recovery = 0.12,
            lateRecovery = 0.10,
            exitTime = 0.05,
            staminaCost = 12,
            blockPressure = 10,
            postureDamage = 10,
            damage = 17,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'aerial', 'tempo' },
        }),
        sword_downslam = makeMove({
            id = 'sword_downslam',
            displayName = 'Falling Edge',
            weaponId = 'sword_basic',
            inputType = 'downslam',
            startup = 0.08,
            preCommit = 0.04,
            commit = 0.04,
            active = 0.20,
            recovery = 0.18,
            lateRecovery = 0.18,
            exitTime = 0.08,
            staminaCost = 18,
            blockPressure = 20,
            postureDamage = 18,
            damage = 22,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'aerial', 'slam', 'heavy' },
        }),
    },
    axe_basic = {
        crushing_arc = makeMove({
            id = 'crushing_arc',
            displayName = 'Crushing Arc',
            weaponId = 'axe_basic',
            inputType = 'attack',
            startup = 0.14,
            preCommit = 0.06,
            commit = 0.06,
            active = 0.18,
            recovery = 0.16,
            lateRecovery = 0.16,
            exitTime = 0.08,
            staminaCost = 14,
            blockPressure = 14,
            postureDamage = 14,
            damage = 20,
            dodgeOpenAt = 0.2,
            dodgeCloseAt = 0.92,
            tags = { 'starter', 'pressure', 'combo_1' },
        }),
        crushing_arc_2 = makeMove({
            id = 'crushing_arc_2',
            displayName = 'Driving Hew',
            weaponId = 'axe_basic',
            inputType = 'attack',
            startup = 0.13,
            preCommit = 0.06,
            commit = 0.06,
            active = 0.18,
            recovery = 0.16,
            lateRecovery = 0.15,
            exitTime = 0.08,
            staminaCost = 15,
            blockPressure = 15,
            postureDamage = 15,
            damage = 21,
            tags = { 'pressure', 'combo_2' },
        }),
        crushing_arc_3 = makeMove({
            id = 'crushing_arc_3',
            displayName = 'Split Guard',
            weaponId = 'axe_basic',
            inputType = 'attack',
            startup = 0.14,
            preCommit = 0.06,
            commit = 0.06,
            active = 0.19,
            recovery = 0.17,
            lateRecovery = 0.15,
            exitTime = 0.08,
            staminaCost = 16,
            blockPressure = 16,
            postureDamage = 16,
            damage = 23,
            tags = { 'pressure', 'combo_3' },
        }),
        crushing_flourish = makeMove({
            id = 'crushing_flourish',
            displayName = 'Breaker Flourish',
            weaponId = 'axe_basic',
            inputType = 'attack',
            startup = 0.18,
            preCommit = 0.07,
            commit = 0.07,
            active = 0.22,
            recovery = 0.20,
            lateRecovery = 0.18,
            exitTime = 0.10,
            staminaCost = 20,
            blockPressure = 24,
            postureDamage = 22,
            damage = 29,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'flourish', 'pressure', 'combo_4' },
        }),
        execution_drop = makeMove({
            id = 'execution_drop',
            displayName = 'Execution Drop',
            weaponId = 'axe_basic',
            inputType = 'heavy_attack',
            startup = 0.20,
            preCommit = 0.08,
            commit = 0.07,
            active = 0.22,
            recovery = 0.18,
            lateRecovery = 0.18,
            exitTime = 0.10,
            staminaCost = 24,
            blockPressure = 24,
            postureDamage = 20,
            damage = 0,
            heavyDamage = 34,
            dodgeOpenAt = 0.24,
            dodgeCloseAt = 0.92,
            tags = { 'heavy', 'critical' },
        }),
        axe_air_cleave = makeMove({
            id = 'axe_air_cleave',
            displayName = 'Air Cleave',
            weaponId = 'axe_basic',
            inputType = 'air_attack',
            startup = 0.08,
            preCommit = 0.04,
            commit = 0.04,
            active = 0.16,
            recovery = 0.14,
            lateRecovery = 0.12,
            exitTime = 0.06,
            staminaCost = 15,
            blockPressure = 13,
            postureDamage = 14,
            damage = 19,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'aerial', 'pressure' },
        }),
        axe_downslam = makeMove({
            id = 'axe_downslam',
            displayName = 'Falling Verdict',
            weaponId = 'axe_basic',
            inputType = 'downslam',
            startup = 0.09,
            preCommit = 0.05,
            commit = 0.05,
            active = 0.22,
            recovery = 0.20,
            lateRecovery = 0.20,
            exitTime = 0.10,
            staminaCost = 20,
            blockPressure = 24,
            postureDamage = 22,
            damage = 26,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'aerial', 'slam', 'pressure' },
        }),
    },
    sword_heavy = {
        greatsword_chain_1 = makeMove({
            id = 'greatsword_chain_1',
            displayName = 'Heavy Draw',
            weaponId = 'sword_heavy',
            inputType = 'attack',
            startup = 0.18,
            preCommit = 0.07,
            commit = 0.06,
            active = 0.20,
            recovery = 0.18,
            lateRecovery = 0.18,
            exitTime = 0.09,
            staminaCost = 16,
            blockPressure = 18,
            postureDamage = 16,
            damage = 24,
            tags = { 'heavy', 'combo_1' },
        }),
        greatsword_chain_2 = makeMove({
            id = 'greatsword_chain_2',
            displayName = 'Shoulder Break',
            weaponId = 'sword_heavy',
            inputType = 'attack',
            startup = 0.19,
            preCommit = 0.08,
            commit = 0.06,
            active = 0.21,
            recovery = 0.19,
            lateRecovery = 0.18,
            exitTime = 0.09,
            staminaCost = 18,
            blockPressure = 19,
            postureDamage = 18,
            damage = 27,
            tags = { 'heavy', 'combo_2' },
        }),
        greatsword_flourish = makeMove({
            id = 'greatsword_flourish',
            displayName = 'Cataclysm Flourish',
            weaponId = 'sword_heavy',
            inputType = 'attack',
            startup = 0.24,
            preCommit = 0.09,
            commit = 0.07,
            active = 0.24,
            recovery = 0.22,
            lateRecovery = 0.20,
            exitTime = 0.10,
            staminaCost = 24,
            blockPressure = 28,
            postureDamage = 24,
            damage = 34,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'heavy', 'flourish', 'combo_3' },
        }),
        greatsword_critical = makeMove({
            id = 'greatsword_critical',
            displayName = 'Abyssal Cleave',
            weaponId = 'sword_heavy',
            inputType = 'heavy_attack',
            startup = 0.28,
            preCommit = 0.10,
            commit = 0.08,
            active = 0.25,
            recovery = 0.24,
            lateRecovery = 0.22,
            exitTime = 0.10,
            staminaCost = 28,
            blockPressure = 30,
            postureDamage = 28,
            damage = 0,
            heavyDamage = 40,
            tags = { 'heavy', 'critical' },
        }),
        greatsword_air_sweep = makeMove({
            id = 'greatsword_air_sweep',
            displayName = 'Air Sweep',
            weaponId = 'sword_heavy',
            inputType = 'air_attack',
            startup = 0.10,
            preCommit = 0.04,
            commit = 0.04,
            active = 0.18,
            recovery = 0.16,
            lateRecovery = 0.14,
            exitTime = 0.06,
            staminaCost = 18,
            blockPressure = 16,
            postureDamage = 16,
            damage = 22,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'aerial', 'heavy' },
        }),
        greatsword_downslam = makeMove({
            id = 'greatsword_downslam',
            displayName = 'Starfall',
            weaponId = 'sword_heavy',
            inputType = 'downslam',
            startup = 0.12,
            preCommit = 0.05,
            commit = 0.05,
            active = 0.24,
            recovery = 0.22,
            lateRecovery = 0.22,
            exitTime = 0.10,
            staminaCost = 22,
            blockPressure = 28,
            postureDamage = 26,
            damage = 32,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'aerial', 'slam', 'heavy' },
        }),
    },
    fist_basic = {
        fist_chain_1 = makeMove({
            id = 'fist_chain_1',
            displayName = 'Jab',
            weaponId = 'fist_basic',
            inputType = 'attack',
            startup = 0.08,
            preCommit = 0.03,
            commit = 0.03,
            active = 0.11,
            recovery = 0.09,
            lateRecovery = 0.08,
            exitTime = 0.04,
            staminaCost = 7,
            blockPressure = 7,
            postureDamage = 5,
            damage = 10,
            tags = { 'starter', 'tempo', 'combo_1' },
        }),
        fist_chain_2 = makeMove({
            id = 'fist_chain_2',
            displayName = 'Cross',
            weaponId = 'fist_basic',
            inputType = 'attack',
            startup = 0.08,
            preCommit = 0.03,
            commit = 0.03,
            active = 0.11,
            recovery = 0.09,
            lateRecovery = 0.08,
            exitTime = 0.04,
            staminaCost = 7,
            blockPressure = 7,
            postureDamage = 5,
            damage = 11,
            tags = { 'tempo', 'combo_2' },
        }),
        fist_chain_3 = makeMove({
            id = 'fist_chain_3',
            displayName = 'Hook',
            weaponId = 'fist_basic',
            inputType = 'attack',
            startup = 0.09,
            preCommit = 0.03,
            commit = 0.03,
            active = 0.12,
            recovery = 0.09,
            lateRecovery = 0.08,
            exitTime = 0.04,
            staminaCost = 8,
            blockPressure = 8,
            postureDamage = 6,
            damage = 12,
            tags = { 'tempo', 'combo_3' },
        }),
        fist_chain_4 = makeMove({
            id = 'fist_chain_4',
            displayName = 'Rising Palm',
            weaponId = 'fist_basic',
            inputType = 'attack',
            startup = 0.09,
            preCommit = 0.04,
            commit = 0.03,
            active = 0.12,
            recovery = 0.10,
            lateRecovery = 0.09,
            exitTime = 0.04,
            staminaCost = 8,
            blockPressure = 8,
            postureDamage = 6,
            damage = 13,
            tags = { 'tempo', 'combo_4' },
        }),
        fist_flourish = makeMove({
            id = 'fist_flourish',
            displayName = 'Flurry Flourish',
            weaponId = 'fist_basic',
            inputType = 'attack',
            startup = 0.11,
            preCommit = 0.04,
            commit = 0.04,
            active = 0.14,
            recovery = 0.12,
            lateRecovery = 0.11,
            exitTime = 0.05,
            staminaCost = 11,
            blockPressure = 11,
            postureDamage = 9,
            damage = 17,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'flourish', 'tempo', 'combo_5' },
        }),
        fist_critical = makeMove({
            id = 'fist_critical',
            displayName = 'Meteor Break',
            weaponId = 'fist_basic',
            inputType = 'heavy_attack',
            startup = 0.14,
            preCommit = 0.05,
            commit = 0.04,
            active = 0.16,
            recovery = 0.14,
            lateRecovery = 0.12,
            exitTime = 0.05,
            staminaCost = 14,
            blockPressure = 12,
            postureDamage = 10,
            damage = 0,
            heavyDamage = 20,
            tags = { 'heavy', 'critical' },
        }),
        fist_air_lunge = makeMove({
            id = 'fist_air_lunge',
            displayName = 'Air Lunge',
            weaponId = 'fist_basic',
            inputType = 'air_attack',
            startup = 0.05,
            preCommit = 0.02,
            commit = 0.02,
            active = 0.10,
            recovery = 0.10,
            lateRecovery = 0.08,
            exitTime = 0.04,
            staminaCost = 9,
            blockPressure = 6,
            postureDamage = 5,
            damage = 11,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'aerial', 'tempo' },
        }),
        fist_downslam = makeMove({
            id = 'fist_downslam',
            displayName = 'Crater Palm',
            weaponId = 'fist_basic',
            inputType = 'downslam',
            startup = 0.07,
            preCommit = 0.03,
            commit = 0.03,
            active = 0.16,
            recovery = 0.14,
            lateRecovery = 0.12,
            exitTime = 0.05,
            staminaCost = 12,
            blockPressure = 10,
            postureDamage = 9,
            damage = 15,
            feintable = false,
            dodgeCancelable = false,
            tags = { 'aerial', 'slam' },
        }),
    },
}

local ActionDefinitions = {}

local function indexOfPhase(phase: ActionPhase): number
    for index, value in ipairs(PHASES) do
        if value == phase then
            return index
        end
    end
    return -1
end

local function validateWindow(window: ActionWindow?, label: string): (boolean, string?)
    if not window then
        return true, nil
    end

    if window.openAt < 0 or window.closeAt > 1 or window.openAt > window.closeAt then
        return false, string.format('invalid_%s_window', label)
    end

    return true, nil
end

function ActionDefinitions.getPhases(): { ActionPhase }
    return PHASES
end

function ActionDefinitions.getWeaponDefinitions(weaponId: string): { [string]: MoveDefinition }?
    return WEAPONS[weaponId]
end

function ActionDefinitions.getMoveDefinition(weaponId: string, moveId: string): MoveDefinition?
    local weaponDefinitions = ActionDefinitions.getWeaponDefinitions(weaponId)
    if not weaponDefinitions then
        return nil
    end
    return weaponDefinitions[moveId]
end

function ActionDefinitions.getDefaultMoveId(weaponId: string, inputType: ActionInputType): string?
    local defaults = WEAPON_DEFAULTS[weaponId]
    if defaults then
        return defaults[inputType]
    end
    return nil
end

function ActionDefinitions.getComboMoveId(weaponId: string, comboStep: number): string?
    local chain = CHAIN_IDS[weaponId]
    if not chain or comboStep < 1 then
        return nil
    end
    return chain[math.clamp(comboStep, 1, #chain)]
end

function ActionDefinitions.getComboLength(weaponId: string): number
    local chain = CHAIN_IDS[weaponId]
    return if chain then #chain else 1
end

function ActionDefinitions.getComboResetWindow(_weaponId: string): number
    return COMBO_RESET_WINDOW
end

function ActionDefinitions.getComboStepForMove(weaponId: string, moveId: string): number?
    local chain = CHAIN_IDS[weaponId]
    if not chain then
        return nil
    end

    for index, candidate in ipairs(chain) do
        if candidate == moveId then
            return index
        end
    end

    return nil
end

function ActionDefinitions.isFlourishMove(weaponId: string, moveId: string): boolean
    local chain = CHAIN_IDS[weaponId]
    if not chain or #chain == 0 then
        return false
    end
    return chain[#chain] == moveId
end

function ActionDefinitions.getWeaponWeightClass(
    weaponId: string
): 'light' | 'medium' | 'heavy' | 'gun'
    local weapon = WeaponConfig[weaponId]
    if weapon then
        return weapon.weightClass
    end
    return 'medium'
end

function ActionDefinitions.getWindow(
    definition: MoveDefinition,
    windowKind: ActionWindowKind
): ActionWindow?
    if windowKind == 'feint' then
        return definition.feintWindow
    end
    if windowKind == 'dodgeCancel' then
        return definition.dodgeCancelWindow
    end
    return definition.hitWindow
end

function ActionDefinitions.getTotalDuration(definition: MoveDefinition): number
    local total = 0
    for _, phase in ipairs(REQUIRED_ACTIVE_PHASES) do
        total += definition.phaseDurations[phase]
    end
    return total
end

function ActionDefinitions.validateMoveDefinition(definition: MoveDefinition): (boolean, string?)
    for _, phase in ipairs(REQUIRED_ACTIVE_PHASES) do
        local duration = definition.phaseDurations[phase]
        if duration == nil then
            return false, string.format('missing_phase_%s', phase)
        end
        if duration < 0 then
            return false, string.format('negative_phase_%s', phase)
        end
    end

    if (definition.phaseDurations :: any)['neutral'] ~= 0 then
        return false, 'neutral_phase_must_be_zero'
    end

    local commitIndex = indexOfPhase(definition.commitPhase)
    local activeIndex = indexOfPhase('active')
    if commitIndex < 0 or commitIndex >= activeIndex then
        return false, 'invalid_commit_phase'
    end

    if
        definition.staminaCost < 0
        or definition.blockPressure < 0
        or definition.postureDamage < 0
    then
        return false, 'negative_combat_value'
    end

    local feintValid, feintReason = validateWindow(definition.feintWindow, 'feint')
    if not feintValid then
        return false, feintReason
    end

    local dodgeValid, dodgeReason = validateWindow(definition.dodgeCancelWindow, 'dodge_cancel')
    if not dodgeValid then
        return false, dodgeReason
    end

    local hitValid, hitReason = validateWindow(definition.hitWindow, 'hit')
    if not hitValid then
        return false, hitReason
    end

    for _, phase in ipairs(PHASES) do
        if not definition.phaseMarkers[phase] then
            return false, string.format('missing_marker_%s', phase)
        end
    end

    if definition.feintable and not definition.feintWindow then
        return false, 'missing_feint_window'
    end

    if definition.dodgeCancelable and not definition.dodgeCancelWindow then
        return false, 'missing_dodge_cancel_window'
    end

    return true, nil
end

function ActionDefinitions.validateWeaponDefinitions(weaponId: string): (boolean, string?)
    local weaponDefinitions = ActionDefinitions.getWeaponDefinitions(weaponId)
    if not weaponDefinitions then
        return false, 'unknown_weapon'
    end

    for moveId, definition in pairs(weaponDefinitions) do
        local valid, reason = ActionDefinitions.validateMoveDefinition(definition)
        if not valid then
            return false, string.format('%s:%s', moveId, reason or 'invalid_definition')
        end
    end

    local defaults = WEAPON_DEFAULTS[weaponId]
    if not defaults then
        return false, 'missing_weapon_defaults'
    end

    if
        not weaponDefinitions[defaults.attack]
        or not weaponDefinitions[defaults.heavy_attack]
        or not weaponDefinitions[defaults.air_attack]
        or not weaponDefinitions[defaults.downslam]
    then
        return false, 'invalid_weapon_defaults'
    end

    return true, nil
end

function ActionDefinitions.validateAll(): (boolean, { string })
    local errors: { string } = {}
    for weaponId in pairs(WEAPONS) do
        local valid, reason = ActionDefinitions.validateWeaponDefinitions(weaponId)
        if not valid then
            table.insert(errors, string.format('%s:%s', weaponId, reason or 'invalid'))
        end
    end
    return #errors == 0, errors
end

return ActionDefinitions
