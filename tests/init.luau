--[[
	Shared test utilities placeholder.
]]

local TestUtils = {}

function TestUtils.createMockPlayerData()
    return {
        sessionId = 'test-session-1',
        characterId = 'test-char-1',
        lastSaved = os.time(),
        level = 1,
        experience = 0,
        lineageId = 'human',
        classId = 'warrior',
        weaponId = 'sword_basic',
        vitality = 120,
        armor = 10,
        attackPower = 18,
        inventory = {},
    }
end

return TestUtils
