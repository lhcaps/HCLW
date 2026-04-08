--[[
	Combat constants and shared formulas.
	These are pure calculations - no side effects.
]]

local Combat = {}

-- Parry window duration based on weapon and traits
function Combat.getParryWindow(baseWindow: number, hasKeenTrait: boolean): number
    if hasKeenTrait then
        return baseWindow + 0.1
    end
    return baseWindow
end

-- Posture damage calculation
function Combat.calculatePostureDamage(
    weaponPostureDamage: number,
    attackPower: number,
    hasBrutalTrait: boolean
): number
    local damage = weaponPostureDamage * (1 + attackPower / 100)
    if hasBrutalTrait then
        damage = damage * 1.15
    end
    return damage
end

-- Posture recovery time
function Combat.getPostureRecoveryTime(baseRecovery: number, hasResilientTrait: boolean): number
    if hasResilientTrait then
        return baseRecovery * 0.8
    end
    return baseRecovery
end

-- Stagger check
function Combat.isStaggered(postureDamage: number, maxPosture: number): boolean
    return postureDamage >= maxPosture
end

return Combat
