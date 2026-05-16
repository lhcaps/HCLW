--[[
    ActionGraph - data-driven combat phase state machine with marker scheduling.
]]
-- selene: allow(incorrect_standard_library_use)

local ActionDefinitions
local CancelGraph

if script then
    ActionDefinitions = require(script.Parent.Parent.Parent.Shared.Combat.ActionDefinitions)
    CancelGraph = require(script.Parent.Parent.Parent.Shared.Combat.CancelGraph)
else
    ActionDefinitions = require('../../shared/Combat/ActionDefinitions')
    CancelGraph = require('../../shared/Combat/CancelGraph')
end

export type ActionMarker = {
    markerId: string,
    at: number,
    phase: string,
    windowKind: string?,
}

export type ActionGraphState = {
    characterId: string,
    playerId: string,
    weaponId: string,
    moveId: string?,
    phase: string,
    phaseStartedAt: number,
    moveStartedAt: number,
    queuedMoveId: string?,
    queuedInputType: string?,
    markerTimeline: { ActionMarker },
    nextMarkerIndex: number,
    currentMarkerId: string?,
}

export type ActionGraphEvent = {
    eventType: string,
    characterId: string,
    playerId: string,
    weaponId: string,
    moveId: string?,
    phase: string,
    timestamp: number,
    markerId: string?,
    windowKind: string?,
}

local ActionGraph = {}

local states: { [string]: ActionGraphState } = {}
local phaseOrder = ActionDefinitions.getPhases()

local function getPhaseIndex(phase: string): number
    for index, value in ipairs(phaseOrder) do
        if value == phase then
            return index
        end
    end
    return -1
end

local function getMove(state: ActionGraphState)
    if not state.moveId then
        return nil
    end
    return ActionDefinitions.getMoveDefinition(state.weaponId, state.moveId)
end

local function getPhaseStartOffset(definition, phase: string): number
    local offset = 0
    for _, value in ipairs(phaseOrder) do
        if value == phase then
            return offset
        end
        offset += definition.phaseDurations[value] or 0
    end
    return offset
end

local function buildMarkerTimeline(definition): { ActionMarker }
    local markers: { ActionMarker } = {}

    for _, phase in ipairs(phaseOrder) do
        if phase ~= 'neutral' then
            table.insert(markers, {
                markerId = definition.phaseMarkers[phase],
                at = getPhaseStartOffset(definition, phase),
                phase = phase,
                windowKind = nil,
            })
        end
    end

    local activeStart = getPhaseStartOffset(definition, 'active')
    local activeDuration = definition.phaseDurations.active
    table.insert(markers, {
        markerId = string.format('%s_hit_open', definition.id),
        at = activeStart + activeDuration * definition.hitWindow.openAt,
        phase = 'active',
        windowKind = 'hit',
    })
    table.insert(markers, {
        markerId = string.format('%s_hit_close', definition.id),
        at = activeStart + activeDuration * definition.hitWindow.closeAt,
        phase = 'active',
        windowKind = 'hit_close',
    })

    table.sort(markers, function(left, right)
        return left.at < right.at
    end)

    return markers
end

local function startMoveInternal(state: ActionGraphState, moveId: string, timestamp: number)
    local definition = ActionDefinitions.getMoveDefinition(state.weaponId, moveId)
    if not definition then
        return nil
    end

    state.moveId = moveId
    state.phase = 'startup'
    state.phaseStartedAt = timestamp
    state.moveStartedAt = timestamp
    state.currentMarkerId = definition.phaseMarkers.startup
    state.markerTimeline = buildMarkerTimeline(definition)
    state.nextMarkerIndex = 2

    return definition
end

local function makeEvent(
    state: ActionGraphState,
    eventType: string,
    timestamp: number,
    markerId: string?,
    windowKind: string?
): ActionGraphEvent
    return {
        eventType = eventType,
        characterId = state.characterId,
        playerId = state.playerId,
        weaponId = state.weaponId,
        moveId = state.moveId,
        phase = state.phase,
        timestamp = timestamp,
        markerId = markerId,
        windowKind = windowKind,
    }
end

function ActionGraph.getOrCreateState(
    characterId: string,
    playerId: string,
    weaponId: string
): ActionGraphState
    if states[characterId] then
        return states[characterId]
    end

    local state: ActionGraphState = {
        characterId = characterId,
        playerId = playerId,
        weaponId = weaponId,
        moveId = nil,
        phase = 'neutral',
        phaseStartedAt = os.clock(),
        moveStartedAt = 0,
        queuedMoveId = nil,
        queuedInputType = nil,
        markerTimeline = {},
        nextMarkerIndex = 1,
        currentMarkerId = nil,
    }
    states[characterId] = state
    return state
end

function ActionGraph.getState(characterId: string): ActionGraphState?
    return states[characterId]
end

function ActionGraph.getCurrentMove(characterId: string)
    local state = states[characterId]
    if not state then
        return nil
    end
    return getMove(state)
end

function ActionGraph.getCurrentPhase(characterId: string): string
    local state = states[characterId]
    if not state then
        return 'neutral'
    end
    return state.phase
end

function ActionGraph.getPhaseProgress(characterId: string, now: number?): number
    local state = states[characterId]
    if not state then
        return 0
    end

    local definition = getMove(state)
    if not definition then
        return 0
    end

    local duration = definition.phaseDurations[state.phase]
    if not duration or duration <= 0 then
        return 1
    end

    local timestamp = now or os.clock()
    return math.min(1, (timestamp - state.phaseStartedAt) / duration)
end

function ActionGraph.isPastCommit(characterId: string): boolean
    local state = states[characterId]
    if not state or not state.moveId then
        return false
    end

    local definition = getMove(state)
    if not definition then
        return false
    end

    return getPhaseIndex(state.phase) >= getPhaseIndex(definition.commitPhase)
end

local function getWindowProgress(state: ActionGraphState, windowKind: string, now: number?): number?
    local definition = getMove(state)
    if not definition then
        return nil
    end

    local timestamp = now or os.clock()

    if windowKind == 'hit' then
        if state.phase ~= 'active' then
            return nil
        end
        return ActionGraph.getPhaseProgress(state.characterId, timestamp)
    end

    if windowKind == 'feint' then
        if state.phase ~= 'startup' and state.phase ~= 'preCommit' then
            return nil
        end
        local startupDuration = definition.phaseDurations.startup
        local preCommitDuration = definition.phaseDurations.preCommit
        local total = startupDuration + preCommitDuration
        if total <= 0 then
            return nil
        end

        local elapsed = timestamp - state.moveStartedAt
        return math.clamp(elapsed / total, 0, 1)
    end

    if windowKind == 'dodgeCancel' then
        if state.phase ~= 'recovery' and state.phase ~= 'lateRecovery' then
            return nil
        end
        local recoveryDuration = definition.phaseDurations.recovery
        local lateRecoveryDuration = definition.phaseDurations.lateRecovery
        local total = recoveryDuration + lateRecoveryDuration
        if total <= 0 then
            return nil
        end

        local recoveryStart = state.moveStartedAt + getPhaseStartOffset(definition, 'recovery')
        local elapsed = timestamp - recoveryStart
        return math.clamp(elapsed / total, 0, 1)
    end

    return nil
end

function ActionGraph.isWindowOpen(characterId: string, windowKind: string, now: number?): boolean
    local state = states[characterId]
    if not state then
        return false
    end

    local definition = getMove(state)
    if not definition then
        return false
    end

    local progress = getWindowProgress(state, windowKind, now)
    if progress == nil then
        return false
    end

    local window = ActionDefinitions.getWindow(definition, windowKind :: any)
    if not window then
        return false
    end

    return progress >= window.openAt and progress <= window.closeAt
end

function ActionGraph.startMove(
    characterId: string,
    playerId: string,
    weaponId: string,
    inputType: string
): {
    valid: boolean,
    started: boolean,
    queued: boolean,
    reason: string?,
    moveId: string?,
    resultingPhase: string,
    markerId: string?,
}
    local moveId = ActionDefinitions.getDefaultMoveId(weaponId, inputType :: any)
    return ActionGraph.startMoveById(characterId, playerId, weaponId, moveId, inputType)
end

function ActionGraph.startMoveById(
    characterId: string,
    playerId: string,
    weaponId: string,
    moveId: string?,
    inputType: string
): {
    valid: boolean,
    started: boolean,
    queued: boolean,
    reason: string?,
    moveId: string?,
    resultingPhase: string,
    markerId: string?,
}
    local state = ActionGraph.getOrCreateState(characterId, playerId, weaponId)
    state.weaponId = weaponId

    if not moveId then
        return {
            valid = false,
            started = false,
            queued = false,
            reason = 'unknown_move',
            moveId = nil,
            resultingPhase = state.phase,
            markerId = state.currentMarkerId,
        }
    end

    if state.phase ~= 'neutral' and state.phase ~= 'exit' then
        if state.queuedMoveId then
            return {
                valid = false,
                started = false,
                queued = false,
                reason = 'move_queued',
                moveId = moveId,
                resultingPhase = state.phase,
                markerId = state.currentMarkerId,
            }
        end

        state.queuedMoveId = moveId
        state.queuedInputType = inputType
        return {
            valid = true,
            started = false,
            queued = true,
            reason = nil,
            moveId = moveId,
            resultingPhase = state.phase,
            markerId = state.currentMarkerId,
        }
    end

    local definition = startMoveInternal(state, moveId, os.clock())
    if not definition then
        return {
            valid = false,
            started = false,
            queued = false,
            reason = 'unknown_move',
            moveId = nil,
            resultingPhase = state.phase,
            markerId = state.currentMarkerId,
        }
    end

    return {
        valid = true,
        started = true,
        queued = false,
        reason = nil,
        moveId = moveId,
        resultingPhase = state.phase,
        markerId = state.currentMarkerId,
    }
end

function ActionGraph.canFeint(characterId: string, now: number?): boolean
    return ActionGraph.isWindowOpen(characterId, 'feint', now)
end

function ActionGraph.canDodgeCancel(
    characterId: string,
    sourceNode: string,
    now: number?
): (boolean, string?)
    local state = states[characterId]
    if not state then
        return false, 'no_state'
    end

    local legal = CancelGraph.isAllowed(sourceNode :: any, 'Dodge')
    if not legal then
        return false, CancelGraph.getRejectedReason(sourceNode :: any, 'Dodge')
    end

    if sourceNode == 'Recovery' or sourceNode == 'LateRecovery' then
        if not ActionGraph.isWindowOpen(characterId, 'dodgeCancel', now) then
            return false, 'wrong_phase'
        end
    end

    return true, nil
end

function ActionGraph.forcePhase(characterId: string, phase: string)
    local state = states[characterId]
    if not state then
        return
    end

    local definition = getMove(state)
    state.phase = phase
    state.phaseStartedAt = os.clock()

    if definition and phase == 'exit' then
        state.markerTimeline = {
            {
                markerId = definition.phaseMarkers.exit,
                at = 0,
                phase = 'exit',
                windowKind = nil,
            },
        }
        state.nextMarkerIndex = 2
        state.moveStartedAt = os.clock()
        state.currentMarkerId = definition.phaseMarkers.exit
    else
        state.currentMarkerId = nil
    end
end

function ActionGraph.update(now: number?): { ActionGraphEvent }
    local timestamp = now or os.clock()
    local events: { ActionGraphEvent } = {}

    for _, state in pairs(states) do
        local definition = getMove(state)
        if not definition then
            continue
        end

        while state.nextMarkerIndex <= #state.markerTimeline do
            local marker = state.markerTimeline[state.nextMarkerIndex]
            if timestamp - state.moveStartedAt < marker.at then
                break
            end

            state.currentMarkerId = marker.markerId
            table.insert(
                events,
                makeEvent(state, 'marker', timestamp, marker.markerId, marker.windowKind)
            )
            state.nextMarkerIndex += 1
        end

        local duration = definition.phaseDurations[state.phase]
        while duration and duration > 0 and timestamp - state.phaseStartedAt >= duration do
            local currentIndex = getPhaseIndex(state.phase)
            local nextPhase = phaseOrder[currentIndex + 1] or 'neutral'
            local nextPhaseStartAt = state.phaseStartedAt + duration

            state.phase = nextPhase
            state.phaseStartedAt = nextPhaseStartAt
            state.currentMarkerId = if nextPhase ~= 'neutral'
                then definition.phaseMarkers[nextPhase]
                else nil

            table.insert(
                events,
                makeEvent(state, 'phase_changed', nextPhaseStartAt, state.currentMarkerId, nil)
            )

            if nextPhase == 'neutral' then
                state.moveId = nil
                state.markerTimeline = {}
                state.nextMarkerIndex = 1
                if state.queuedMoveId then
                    local queuedMoveId = state.queuedMoveId
                    state.queuedMoveId = nil
                    state.queuedInputType = nil
                    local queuedDefinition =
                        startMoveInternal(state, queuedMoveId, nextPhaseStartAt)
                    if queuedDefinition then
                        table.insert(
                            events,
                            makeEvent(
                                state,
                                'queued_move_started',
                                nextPhaseStartAt,
                                state.currentMarkerId,
                                nil
                            )
                        )
                    end
                end
                break
            end

            duration = definition.phaseDurations[state.phase]
        end
    end

    return events
end

function ActionGraph.clearState(characterId: string)
    states[characterId] = nil
end

function ActionGraph.getAllStates(): { [string]: ActionGraphState }
    return states
end

function ActionGraph.clearAll()
    table.clear(states)
end

return ActionGraph
