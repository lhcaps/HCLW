--[[
    MoveAccessRules — class-to-weapon and class-to-move-tag permission matrix.
    Governs which weapon archetypes and move tags are allowed, discouraged, or denied per class.
]]

export type WeaponAccessDecision = 'allowed' | 'discouraged' | 'denied'

export type MoveTagDecision = 'allowed' | 'restricted' | 'locked' | 'denied'

export type WeaponAccessMatrix = { [string]: WeaponAccessDecision }

export type MoveTagAccessMatrix = { [string]: MoveTagDecision }

local MoveAccessRules = {}

-- Weapon archetype access per class
local WEAPON_ACCESS: { [string]: WeaponAccessMatrix } = {
    vanguard = {
        sword = 'allowed',
        axe = 'allowed',
        hammer = 'denied',
        spear = 'denied',
        fist = 'denied',
        bow = 'denied',
    },
    duelist = {
        sword = 'allowed',
        axe = 'allowed',
        hammer = 'denied',
        spear = 'allowed',
        fist = 'denied',
        bow = 'denied',
    },
    arcanist = {
        sword = 'allowed',
        axe = 'denied',
        hammer = 'denied',
        spear = 'denied',
        fist = 'denied',
        bow = 'allowed',
    },
}

-- Move tag access per class
local MOVE_TAG_ACCESS: { [string]: MoveTagAccessMatrix } = {
    vanguard = {
        Guard = 'allowed',
        Anchor = 'allowed',
        Break = 'allowed',
        Feint = 'restricted',
        Tempo = 'allowed',
        Riposte = 'restricted',
        Focus = 'denied',
        Delay = 'denied',
        Zone = 'denied',
        Mark = 'denied',
        CleanEvade = 'allowed',
    },
    duelist = {
        Guard = 'allowed',
        Anchor = 'restricted',
        Break = 'restricted',
        Feint = 'allowed',
        Tempo = 'allowed',
        Riposte = 'allowed',
        Focus = 'denied',
        Delay = 'denied',
        Zone = 'restricted',
        Mark = 'denied',
        CleanEvade = 'allowed',
    },
    arcanist = {
        Guard = 'restricted',
        Anchor = 'denied',
        Break = 'denied',
        Feint = 'restricted',
        Tempo = 'restricted',
        Riposte = 'denied',
        Focus = 'allowed',
        Delay = 'allowed',
        Zone = 'allowed',
        Mark = 'allowed',
        CleanEvade = 'allowed',
    },
}

function MoveAccessRules.getWeaponAccess(classId: string, archetype: string): WeaponAccessDecision
    local classMatrix = WEAPON_ACCESS[classId]
    if not classMatrix then
        return 'denied'
    end
    return classMatrix[archetype] or 'denied'
end

function MoveAccessRules.getDefaultWeaponForClass(classId: string): string
    if classId == 'arcanist' then
        return 'sword_basic'
    end
    return 'sword_basic'
end

function MoveAccessRules.canUseWeaponArchetype(classId: string, archetype: string): boolean
    local access = MoveAccessRules.getWeaponAccess(classId, archetype)
    return access == 'allowed'
end

function MoveAccessRules.getMoveTagAccess(classId: string, moveTag: string): MoveTagDecision
    local classMatrix = MOVE_TAG_ACCESS[classId]
    if not classMatrix then
        return 'denied'
    end
    return classMatrix[moveTag] or 'denied'
end

function MoveAccessRules.canUseMoveTag(classId: string, moveTag: string): boolean
    local access = MoveAccessRules.getMoveTagAccess(classId, moveTag)
    return access == 'allowed'
end

function MoveAccessRules.isMoveTagRestricted(classId: string, moveTag: string): boolean
    return MoveAccessRules.getMoveTagAccess(classId, moveTag) == 'restricted'
end

function MoveAccessRules.isMoveTagDenied(classId: string, moveTag: string): boolean
    local access = MoveAccessRules.getMoveTagAccess(classId, moveTag)
    return access == 'denied' or access == 'restricted'
end

function MoveAccessRules.checkMoveTags(
    classId: string,
    moveTags: { string }
): {
    allAllowed: boolean,
    deniedTags: { string },
    restrictedTags: { string },
}
    local deniedTags: { string } = {}
    local restrictedTags: { string } = {}
    for _, tag in ipairs(moveTags) do
        local access = MoveAccessRules.getMoveTagAccess(classId, tag)
        if access == 'denied' then
            table.insert(deniedTags, tag)
        elseif access == 'restricted' then
            table.insert(restrictedTags, tag)
        end
    end
    return {
        allAllowed = #deniedTags == 0 and #restrictedTags == 0,
        deniedTags = deniedTags,
        restrictedTags = restrictedTags,
    }
end

return MoveAccessRules
