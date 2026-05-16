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
    local part1 = string.format('%04x%04x', math.random(0, 0xFFFF), math.random(0, 0xFFFF))
    local part2 = string.format('%04x', math.random(0, 0xFFFF))
    local part3 = string.format('%04x', math.random(0, 0xFFFF))
    local part4 = string.format('%04x', math.random(0, 0xFFFF))
    local part5 = string.format(
        '%04x%04x%04x',
        math.random(0, 0xFFFF),
        math.random(0, 0xFFFF),
        math.random(0, 0xFFFF)
    )

    return string.format('%s-%s-%s-%s-%s', part1, part2, part3, part4, part5)
end

function Utils.generateCorrelationId(prefix: string?): string
    local safePrefix = prefix or 'evt'
    return string.format('%s-%s', safePrefix, Utils.generateId())
end

-- Check if timestamp is within window
function Utils.isWithinWindow(
    currentTime: number,
    eventTime: number,
    windowSeconds: number
): boolean
    return math.abs(currentTime - eventTime) <= windowSeconds
end

function Utils.shallowCopy<T>(source: T): T
    local target = table.clone(source :: any)
    return target :: any
end

function Utils.tableContains(list: { any }, target: any): boolean
    for _, value in ipairs(list) do
        if value == target then
            return true
        end
    end
    return false
end

return Utils
