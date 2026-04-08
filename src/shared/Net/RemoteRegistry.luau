--[[
    RemoteRegistry - Central registry for all RemoteEvents and RemoteFunctions.
    Ensures consistent naming and type-safe access to network endpoints.
    All remotes must be defined here before use.
]]

local ReplicatedStorage = game:GetService('ReplicatedStorage')

local RemoteRegistry = {}

-- Remote names (must match exactly)
local REMOTE_NAMES = {
    -- Combat
    COMBAT_INPUT = 'CombatInput',
    COMBAT_RESULT = 'CombatResult',
    COMBAT_STATE_UPDATE = 'CombatStateUpdate',

    -- Dungeon
    DUNGEON_JOIN = 'DungeonJoin',
    DUNGEON_LEAVE = 'DungeonLeave',
    DUNGEON_STATE = 'DungeonState',

    -- Save/Load
    SAVE_DATA = 'SaveData',
    LOAD_DATA = 'LoadData',
    SAVE_RESULT = 'SaveResult',

    -- Player
    PLAYER_READY = 'PlayerReady',
    PLAYER_DIED = 'PlayerDied',

    -- Locomotion / Movement
    LOCOMOTION_INPUT = 'LocomotionInput',
    LOCOMOTION_UPDATE = 'LocomotionUpdate',
}

export type RemoteName =
    | 'COMBAT_INPUT'
    | 'COMBAT_RESULT'
    | 'COMBAT_STATE_UPDATE'
    | 'DUNGEON_JOIN'
    | 'DUNGEON_LEAVE'
    | 'DUNGEON_STATE'
    | 'SAVE_DATA'
    | 'LOAD_DATA'
    | 'SAVE_RESULT'
    | 'PLAYER_READY'
    | 'PLAYER_DIED'
    | 'LOCOMOTION_INPUT'
    | 'LOCOMOTION_UPDATE'

-- Folder structure
local SHARED_FOLDER_NAME = 'HCLW_Remotes'

-- Cache for created remotes (avoid creating duplicates)
local remoteCache: { [string]: RemoteEvent | RemoteFunction } = {}

-- Create/get the remotes folder
local function getOrCreateRemotesFolder(): Folder
    local existing = ReplicatedStorage:FindFirstChild(SHARED_FOLDER_NAME)
    if existing then
        return existing :: Folder
    end

    local folder = Instance.new('Folder')
    folder.Name = SHARED_FOLDER_NAME
    folder.Parent = ReplicatedStorage
    return folder
end

-- Create a RemoteEvent
function RemoteRegistry.getRemoteEvent(name: RemoteName): RemoteEvent
    local fullName = REMOTE_NAMES[name]
    assert(fullName, `Remote name '{name}' not found in registry`)

    if remoteCache[fullName] then
        return remoteCache[fullName] :: RemoteEvent
    end

    local folder = getOrCreateRemotesFolder()
    local remote = folder:FindFirstChild(fullName)

    if not remote then
        remote = Instance.new('RemoteEvent')
        remote.Name = fullName
        remote.Parent = folder
    end

    remoteCache[fullName] = remote :: RemoteEvent
    return remote :: RemoteEvent
end

-- Create a RemoteFunction
function RemoteRegistry.getRemoteFunction(name: RemoteName): RemoteFunction
    local fullName = REMOTE_NAMES[name]
    assert(fullName, `Remote name '{name}' not found in registry`)

    if remoteCache[fullName] then
        return remoteCache[fullName] :: RemoteFunction
    end

    local folder = getOrCreateRemotesFolder()
    local remote = folder:FindFirstChild(fullName)

    if not remote then
        remote = Instance.new('RemoteFunction')
        remote.Name = fullName
        remote.Parent = folder
    end

    remoteCache[fullName] = remote :: RemoteFunction
    return remote :: RemoteFunction
end

-- Check if a remote exists (for tests)
function RemoteRegistry.remoteExists(name: RemoteName): boolean
    local fullName = REMOTE_NAMES[name]
    if not fullName then
        return false
    end

    local folder = getOrCreateRemotesFolder()
    return folder:FindFirstChild(fullName) ~= nil
end

-- Get all remote names (for validation)
function RemoteRegistry.getAllRemoteNames(): { string }
    local names: { string } = {}
    for _, name in pairs(REMOTE_NAMES) do
        table.insert(names, name)
    end
    return names
end

-- Initialize all remotes (call once at game start)
function RemoteRegistry.initialize(): ()
    local folder = getOrCreateRemotesFolder()

    for _: RemoteName, fullName in pairs(REMOTE_NAMES) do
        if not folder:FindFirstChild(fullName) then
            local remote = Instance.new('RemoteEvent')
            remote.Name = fullName
            remote.Parent = folder
        end
    end
end

-- Clear cache (for tests)
function RemoteRegistry.clearCache(): ()
    remoteCache = {}
end

return RemoteRegistry
