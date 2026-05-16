--[[
    Profile schema helpers.
]]

local ProfileSchema = {}

export type CharacterProfile = {
    characterId: string,
    classId: string,
    lineageId: string,
    traitIds: { string },
    level: number,
    experience: number,
    corruption: number,
    archivedAt: number?,
    deathRecordId: string?,
}

export type AccountProfile = {
    accountId: string,
    activeCharacterId: string?,
    characters: { [string]: CharacterProfile },
    meta: {
        createdAt: number,
        updatedAt: number,
        schemaVersion: number,
    },
}

function ProfileSchema.createCharacter(characterId: string): CharacterProfile
    return {
        characterId = characterId,
        classId = 'vanguard',
        lineageId = 'human',
        traitIds = {},
        level = 1,
        experience = 0,
        corruption = 0,
        archivedAt = nil,
        deathRecordId = nil,
    }
end

function ProfileSchema.createAccount(accountId: string, characterId: string): AccountProfile
    local character = ProfileSchema.createCharacter(characterId)
    local now = os.time()
    return {
        accountId = accountId,
        activeCharacterId = characterId,
        characters = {
            [characterId] = character,
        },
        meta = {
            createdAt = now,
            updatedAt = now,
            schemaVersion = 1,
        },
    }
end

return ProfileSchema
