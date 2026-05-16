--[[
    Protocol contracts grouped by subsystem.
]]

export type TraceEnvelope = {
    correlationId: string,
    sequenceNumber: number,
    clientTimestamp: number,
    serverTimestamp: number?,
}

export type CombatIntent = TraceEnvelope & {
    actorId: string,
    inputType: string,
    actionId: string?,
    targetId: string?,
    sourceState: string?,
}

export type PersistenceRequest = TraceEnvelope & {
    playerId: string,
    operation: 'load' | 'save' | 'flush' | 'archive',
    data: { [string]: any }?,
}

export type PersistenceResponse = {
    success: boolean,
    error: string?,
    timestamp: number,
    version: number,
    correlationId: string?,
}

export type QueueTicketRequest = {
    queueId: string,
    playerId: string,
    partyId: string?,
    region: string,
}

export type QueueTicketResponse = {
    accepted: boolean,
    ticketId: string?,
    reason: string?,
    expiresAt: number?,
}

export type DungeonJoinResponse = {
    instanceId: string?,
    success: boolean,
    error: string?,
}

return nil
