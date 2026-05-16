local DebugInputTracker = {}

type InputEntry = {
    label: string,
    action: string?,
    at: number,
}

local MAX_ENTRIES = 8
local CHAIN_RESET_SECONDS = 1.35

local entries: { InputEntry } = {}
local heldLabels: { [string]: boolean } = {}
local lastAction = 'none'

local function trimEntries()
    while #entries > MAX_ENTRIES do
        table.remove(entries, 1)
    end
end

function DebugInputTracker.record(label: string, action: string?)
    local now = os.clock()
    if #entries > 0 and now - entries[#entries].at > CHAIN_RESET_SECONDS then
        table.clear(entries)
    end

    table.insert(entries, {
        label = label,
        action = action,
        at = now,
    })
    trimEntries()

    if action and action ~= '' then
        lastAction = action
    else
        lastAction = label
    end
end

function DebugInputTracker.setHeld(label: string, held: boolean)
    heldLabels[label] = held == true
end

function DebugInputTracker.clear()
    table.clear(entries)
    table.clear(heldLabels)
    lastAction = 'none'
end

function DebugInputTracker.getSnapshot(): {
    chain: string,
    action: string,
    held: string,
}
    local chainParts = {}
    for _, entry in ipairs(entries) do
        table.insert(chainParts, entry.label)
    end

    local heldParts = {}
    for label, held in pairs(heldLabels) do
        if held then
            table.insert(heldParts, label)
        end
    end
    table.sort(heldParts)

    return {
        chain = if #chainParts > 0 then table.concat(chainParts, ' + ') else 'none',
        action = lastAction,
        held = if #heldParts > 0 then table.concat(heldParts, ' + ') else 'none',
    }
end

return DebugInputTracker
