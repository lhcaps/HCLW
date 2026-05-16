# Refactor Map

## Status Legend

- `Keep`
- `Keep+Expand`
- `Rewrite`
- `Replace`
- `Legacy`

## Shared

| Path | Status | Reason |
|------|--------|--------|
| `src/shared/Config/CombatConfig.luau` | `Keep+Expand` | Good baseline config, missing V2 enums and richer defensive schema |
| `src/shared/Config/MovementConfig.luau` | `Keep+Expand` | Good baseline, missing grounded state and traversal governance detail |
| `src/shared/Config/WeaponConfig.luau` | `Rewrite` | Current timeline model must become action-definition centric |
| `src/shared/Config/ClassConfig.luau` | `Rewrite` | Canon names and stat framework differ from blueprint |
| `src/shared/Config/LineageConfig.luau` | `Rewrite` | Canon lineages differ from blueprint |
| `src/shared/Config/TraitConfig.luau` | `Rewrite` | Needs 8-12 blueprint-aligned traits and compatibility metadata |
| `src/shared/Net/RemoteRegistry.luau` | `Keep+Expand` | Good centralization; needs authoritative vs debug channel split |
| `src/shared/Types/CombatTypes.luau` | `Rewrite` | Missing correlation id, resolver outcome taxonomy, trace payloads |
| `src/shared/Types/MovementTypes.luau` | `Keep+Expand` | Needs full grounded grammar and CombatTag coupling |
| `src/shared/Protocol/init.luau` | `Replace` | Current protocol shell is too thin and partially stale |
| `src/shared/Enums/init.luau` | `Keep+Expand` | Needs richer state enums for death, queue, corruption, telemetry |
| `src/shared/Utils/init.luau` | `Keep+Expand` | Fine pure helper base; add deterministic ids and time helpers |
| `src/shared/Combat/init.luau` | `Legacy` | Placeholder bridge; superseded by richer combat modules |

## Server Combat And Movement

| Path | Status | Reason |
|------|--------|--------|
| `src/server/Services/CombatService.luau` | `Rewrite` | Must route through defense resolver, action graph, telemetry, anti-abuse |
| `src/server/Services/MovementService.luau` | `Rewrite` | Must own grounded locomotion and dodge bridge cleanly |
| `src/server/Systems/AttackStateMachine.luau` | `Replace` | Too tied to linear timeline model |
| `src/server/Systems/ParryStateMachine.luau` | `Keep+Expand` | Can contribute to defense state but must integrate with resolver |
| `src/server/Systems/PostureSystem.luau` | `Rewrite` | Must follow posture matrix and CombatTag penalties |
| `src/server/Movement/DodgeSystem.luau` | `Rewrite` | Owns authoritative dodge flow and cancel bridge |
| `src/server/Movement/LocomotionStateMachine.luau` | `Keep+Expand` | Useful baseline with state guards; needs full state model |
| `src/server/Systems/StaminaSystem.luau` | `Keep+Expand` | Reusable baseline for combat and locomotion costs |

## Server Future Systems

| Path | Status | Reason |
|------|--------|--------|
| `src/server/Data/init.luau` | `Replace` | Placeholder only; needs real persistence adapter/service |
| `src/server/Dungeon/init.luau` | `Replace` | Placeholder only; needs dungeon lifecycle services |
| `src/server/Matchmaking/init.luau` | `Replace` | Placeholder only; needs queue and instance orchestration |
| `src/server/Services/init.luau` | `Keep+Expand` | Can become service bootstrap index |

## Client

| Path | Status | Reason |
|------|--------|--------|
| `src/client/Controllers/CombatController.luau` | `Rewrite` | Keyboard/mouse bootstrap should stay thin over shared combat state |
| `src/client/Controllers/MovementController.luau` | `Keep+Expand` | Can stay as intent/prediction wrapper after contracts update |
| `src/client/UI/Debug/MovementDebugPanel.luau` | `Keep+Expand` | Useful debug surface; update to new telemetry/state fields |
| `src/client/Camera/**` | `Keep` | Out of immediate kernel scope |
| `src/client/UI/init.luau` | `Keep` | Bootstrap only |

## Tests

| Path | Status | Reason |
|------|--------|--------|
| `tests/run-repo-checks.ps1` | `Keep+Expand` | Good smoke base; needs regression wiring |
| `tests/Combat/*.spec.luau` | `Rewrite` | Many specs are isolated mocks, not trustworthy module tests |
| `tests/Movement/*.spec.luau` | `Rewrite` | Same issue as combat specs |
| `tests/init.luau` | `Keep+Expand` | Useful location for shared fixtures and doubles |
