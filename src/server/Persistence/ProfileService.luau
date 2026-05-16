--[[
    ProfileService - load/save/session-lock orchestration.
]]
-- selene: allow(incorrect_standard_library_use)

local GameConfig
local ProfileSchema
local Utils
local TelemetryService
local InMemoryProfileAdapter

if script then
    GameConfig = require(script.Parent.Parent.Parent.Shared.Config.GameConfig)
    ProfileSchema = require(script.Parent.Parent.Parent.Shared.Persistence.ProfileSchema)
    Utils = require(script.Parent.Parent.Parent.Shared.Utils)
    TelemetryService = require(script.Parent.Parent.Services.TelemetryService)
    InMemoryProfileAdapter = require(script.Parent.InMemoryProfileAdapter)
else
    GameConfig = require('../../shared/Config/GameConfig')
    ProfileSchema = require('../../shared/Persistence/ProfileSchema')
    Utils = require('../../shared/Utils')
    TelemetryService = require('../Services/TelemetryService')
    InMemoryProfileAdapter = require('./InMemoryProfileAdapter')
end

local ProfileService = {}

local activeSessions: { [string]: string } = {}
local dirtyProfiles: { [string]: any } = {}

function ProfileService.loadAccount(
    accountId: string,
    characterId: string?
): (boolean, any, string?)
    local sessionId = Utils.generateCorrelationId('session')
    if not InMemoryProfileAdapter.acquireLock(accountId, sessionId) then
        TelemetryService.emit('session_conflict', {
            accountId = accountId,
        })
        return false, nil, 'session_conflict'
    end

    local profile = InMemoryProfileAdapter.loadAccount(accountId)
    if not profile then
        profile = ProfileSchema.createAccount(
            accountId,
            characterId or Utils.generateCorrelationId('char')
        )
        InMemoryProfileAdapter.saveAccount(accountId, profile)
    end

    activeSessions[accountId] = sessionId
    TelemetryService.emit('profile_loaded', {
        accountId = accountId,
        sessionId = sessionId,
    })

    return true, profile, sessionId
end

function ProfileService.saveAccount(accountId: string, profile: any): (boolean, string?)
    local sessionId = activeSessions[accountId]
    if not sessionId then
        return false, 'no_active_session'
    end

    profile.meta.updatedAt = os.time()
    dirtyProfiles[accountId] = profile
    InMemoryProfileAdapter.saveAccount(accountId, profile)
    TelemetryService.emit('profile_saved', {
        accountId = accountId,
        sessionId = sessionId,
    })
    return true, nil
end

function ProfileService.flushAccount(accountId: string): (boolean, string?)
    local profile = dirtyProfiles[accountId]
    if not profile then
        return true, nil
    end
    return ProfileService.saveAccount(accountId, profile)
end

function ProfileService.endSession(accountId: string)
    local sessionId = activeSessions[accountId]
    if not sessionId then
        return
    end

    ProfileService.flushAccount(accountId)
    InMemoryProfileAdapter.releaseLock(accountId, sessionId)
    activeSessions[accountId] = nil
    TelemetryService.emit('session_released', {
        accountId = accountId,
        sessionId = sessionId,
    })
end

function ProfileService.getAutosaveIntervalSeconds(): number
    return GameConfig.autoSaveIntervalSeconds
end

function ProfileService.getActiveSessionId(accountId: string): string?
    return activeSessions[accountId]
end

return ProfileService
