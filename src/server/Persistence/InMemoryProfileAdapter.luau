--[[
    In-memory persistence adapter for deterministic local testing.
]]

local InMemoryProfileAdapter = {}

local accounts: { [string]: any } = {}
local locks: { [string]: string } = {}
local deathRecords: { [string]: any } = {}

function InMemoryProfileAdapter.loadAccount(accountId: string)
    return accounts[accountId]
end

function InMemoryProfileAdapter.saveAccount(accountId: string, profile: any)
    accounts[accountId] = profile
    return true
end

function InMemoryProfileAdapter.acquireLock(accountId: string, sessionId: string): boolean
    if locks[accountId] and locks[accountId] ~= sessionId then
        return false
    end
    locks[accountId] = sessionId
    return true
end

function InMemoryProfileAdapter.releaseLock(accountId: string, sessionId: string)
    if locks[accountId] == sessionId then
        locks[accountId] = nil
    end
end

function InMemoryProfileAdapter.writeDeathRecord(recordId: string, deathRecord: any)
    deathRecords[recordId] = deathRecord
end

function InMemoryProfileAdapter.readDeathRecord(recordId: string)
    return deathRecords[recordId]
end

function InMemoryProfileAdapter.clear()
    table.clear(accounts)
    table.clear(locks)
    table.clear(deathRecords)
end

return InMemoryProfileAdapter
