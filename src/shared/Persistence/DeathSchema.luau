--[[
    Death state machine schema.
]]

export type DeathState = 'alive' | 'downed' | 'death_pending' | 'dead' | 'archived'

export type DeathRecord = {
    deathRecordId: string,
    characterId: string,
    killerId: string?,
    state: DeathState,
    createdAt: number,
    resolvedAt: number?,
    location: string?,
    cause: string,
    archivedAt: number?,
}

local DeathSchema = {}

function DeathSchema.createRecord(
    deathRecordId: string,
    characterId: string,
    cause: string
): DeathRecord
    return {
        deathRecordId = deathRecordId,
        characterId = characterId,
        killerId = nil,
        state = 'downed',
        createdAt = os.time(),
        resolvedAt = nil,
        location = nil,
        cause = cause,
        archivedAt = nil,
    }
end

return DeathSchema
