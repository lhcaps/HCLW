--[[
	Utility functions for HCLW.
	These are pure functions with no side effects.
	Never require server or client modules from here.
]]

local Utils = {}

-- Clamp a value between min and max
function Utils.clamp(value: number, min: number, max: number): number
    if value < min then
        return min
    elseif value > max then
        return max
    end
    return value
end

-- Linear interpolation
function Utils.lerp(a: number, b: number, t: number): number
    return a + (b - a) * Utils.clamp(t, 0, 1)
end

-- Calculate damage with modifiers
function Utils.calculateDamage(
    baseDamage: number,
    attackPower: number,
    armor: number,
    critChance: number,
    isCrit: boolean
): (number, boolean)
    local finalDamage = baseDamage * (1 + attackPower / 100)
    if armor > 0 then
        finalDamage = finalDamage * (1 - armor / (armor + 100))
    end
    if isCrit or (critChance > 0 and math.random() < critChance) then
        finalDamage = finalDamage * 1.5
        return math.floor(finalDamage), true
    end
    return math.floor(finalDamage), false
end

-- Generate a simple unique ID
function Utils.generateId(): string
    return string.format('%08x', math.random(1, 0xFFFFFFFF))
        .. '-'
        .. string.format('%04x', math.random(1, 0xFFFF))
        .. '-'
        .. string.format('%04x', math.random(1, 0xFFFF))
        .. '-'
        .. string.format('%04x', math.random(1, 0xFFFF))
        .. '-'
        .. string.format('%012x', math.random(1, 0xFFFFFFFFFFFF))
end

-- Check if timestamp is within window
function Utils.isWithinWindow(
    currentTime: number,
    eventTime: number,
    windowSeconds: number
): boolean
    return math.abs(currentTime - eventTime) <= windowSeconds
end

return Utils
