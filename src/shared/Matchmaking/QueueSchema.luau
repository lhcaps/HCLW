--[[
    Queue ticket helpers and allocation contracts.
]]

local QueueSchema = {}

export type QueueTicket = {
    ticketId: string,
    queueId: string,
    playerId: string,
    partyId: string?,
    region: string,
    enqueuedAt: number,
    expiresAt: number,
    state: QueueTicketState,
    buildSnapshotHash: string?,
}

export type QueueTicketState =
    'waiting'
    | 'queued'
    | 'allocating'
    | 'allocated'
    | 'expired'
    | 'orphaned'

export type AllocationPayload = {
    sliceId: string,
    runSeed: number,
    playerList: { PlayerReservation },
    classLineageTraitSnapshot: { [string]: CharacterBuildSnapshot },
    corruptionBaseline: { [string]: number },
    versionHash: string,
    timestamp: number,
}

export type PlayerReservation = {
    playerId: string,
    characterId: string,
    ticketId: string,
}

export type CharacterBuildSnapshot = {
    classId: string,
    lineageId: string,
    traitIds: { string },
    weaponId: string?,
}

function QueueSchema.createTicket(
    ticketId: string,
    queueId: string,
    playerId: string,
    region: string,
    expiresAt: number,
    partyId: string?
): QueueTicket
    return {
        ticketId = ticketId,
        queueId = queueId,
        playerId = playerId,
        partyId = partyId,
        region = region,
        enqueuedAt = os.time(),
        expiresAt = expiresAt,
        state = 'waiting',
        buildSnapshotHash = nil,
    }
end

function QueueSchema.newAllocationPayload(
    sliceId: string,
    runSeed: number,
    playerList: { PlayerReservation },
    classLineageTraitSnapshot: { [string]: CharacterBuildSnapshot },
    corruptionBaseline: { [string]: number },
    versionHash: string
): AllocationPayload
    return {
        sliceId = sliceId,
        runSeed = runSeed,
        playerList = playerList,
        classLineageTraitSnapshot = classLineageTraitSnapshot,
        corruptionBaseline = corruptionBaseline,
        versionHash = versionHash,
        timestamp = os.time(),
    }
end

return QueueSchema
