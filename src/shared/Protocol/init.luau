--[[
	Network protocol definitions.
	These define the schema for all RemoteEvents and RemoteFunctions.
]]

export type CombatAttackRequest = {
    targetId: string,
    attackIndex: number,
    comboStep: number,
    timestamp: number,
}

export type CombatAttackResponse = {
    success: boolean,
    hitResult: string,
    damage: number,
    postureDamage: number,
}

export type ParryAttemptRequest = {
    attackerId: string,
    timestamp: number,
}

export type ParryAttemptResponse = {
    success: boolean,
    parried: boolean,
    windowUsed: number,
}

export type PlayerDataSync = {
    sessionId: string,
    data: { [string]: any },
    version: number,
}

export type DungeonJoinRequest = {
    dungeonId: string,
}

export type DungeonJoinResponse = {
    instanceId: string,
    success: boolean,
    error: string?,
}

export type SaveDataRequest = {
    playerId: string,
    operation: string,
    data: { [string]: any },
}

export type SaveDataResponse = {
    success: boolean,
    error: string?,
    timestamp: number,
    version: number,
}

return nil
