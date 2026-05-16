--[[
    ClassDoctrineAudit — developer tool to verify class identity in combat logs.
    Answers: "why does this build feel like Vanguard/Duelist/Arcanist?"
]]

local ClassDoctrine

if script then
    ClassDoctrine = require(script.Parent.Parent.Parent.Shared.Progression.ClassDoctrine)
else
    ClassDoctrine = require('../../shared/Progression/ClassDoctrine')
end

local ClassDoctrineAudit = {}

function ClassDoctrineAudit.getWhyItFeelsLike(classId: string, _weaponId: string?): string
    local doctrine = ClassDoctrine.get(classId)
    if not doctrine then
        return 'unknown_class'
    end

    local lines: { string } = {
        `Class: {doctrine.id}`,
        `Doctrine tags: {table.concat(doctrine.doctrineTags, ', ')}`,
        `Preferred move tags: {table.concat(doctrine.preferredMoveTags, ', ')}`,
        `Restricted move tags: {table.concat(doctrine.restrictedMoveTags, ', ')}`,
        `Guard efficiency: {doctrine.guardEfficiency}x`,
        `Posture stability: {doctrine.postureStability}x`,
        `Stagger resistance: {math.floor(doctrine.staggerResistance * 100)}%`,
        `Dodge burden: {doctrine.dodgeBurden}x stamina`,
        `Recovery agility: {doctrine.recoveryAgility}x speed`,
        `Weakness: {doctrine.weakness}`,
    }

    return table.concat(lines, '\n')
end

function ClassDoctrineAudit.getClassComparison(classIds: { string }): { [string]: any }
    local result: { [string]: any } = {}
    for _, cid in ipairs(classIds) do
        local doctrine = ClassDoctrine.get(cid)
        if doctrine then
            result[cid] = {
                doctrineTags = doctrine.doctrineTags,
                guardEfficiency = doctrine.guardEfficiency,
                staggerResistance = doctrine.staggerResistance,
                dodgeBurden = doctrine.dodgeBurden,
                recoveryAgility = doctrine.recoveryAgility,
            }
        end
    end
    return result
end

function ClassDoctrineAudit.auditWeaponForClass(
    _classId: string,
    _weaponId: string?
): {
    allowed: boolean,
    reason: string?,
    archetype: string?,
}
    return {
        allowed = true,
        reason = nil,
        archetype = 'sword',
    }
end

return ClassDoctrineAudit
