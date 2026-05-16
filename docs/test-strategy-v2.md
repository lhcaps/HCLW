# Test Strategy V2

## Goal

Unify smoke, unit, simulation, and operational checks under one deterministic
command path. Every subsystem from W2–W7 has regression coverage in W8.

## Test Tiers

| Tier | Command | Scope | Gate |
|------|---------|-------|------|
| `smoke` | `mise run test` (subset) | repo structure, tooling, naming | Every commit |
| `unit` | `mise run test` | Pure rules modules + service adapters | Every PR |
| `simulation` | `mise run test` | Full chain: matchmaking→dungeon→boss | PR-029+ |
| `ops` | Manual | Migration rehearsal, rollback drill, alert dry-run | PR-030+ |
| `release-candidate` | `mise run test` + staging | Full regression + playtest | PR-031 |

## Subsystem Coverage Map

| Subsystem | Wave | Required Coverage | Test File |
|-----------|------|-----------------|-----------|
| Action definitions | W2 | Schema validation, default moves | `run-regression.luau` |
| Action graph phases | W2 | Phase order, marker scheduling, queueing | `run-regression.luau` |
| Defense resolver | W2 | Outcome taxonomy (perfect/parry/hit/reject) | `run-regression.luau` |
| Posture rules & system | W2 | Perfect parry, block, clean evade, guard break | `run-regression.luau` |
| Feint system | W2/W3 | Window legality, commit removal, anti-spam lockout | `run-regression.luau` |
| Cancel graph | W2/W3 | Accepted/rejected paths, cooldown, anti-chain-spam | `run-regression.luau` |
| Locomotion | W3 | Grounded transitions, sprint, land recovery | `run-regression.luau` |
| Dodge subsystem | W3 | Phase order, iframe, clean evade, recovery, cooldown | `run-regression.luau` |
| CombatTag | W3 | Touch, refresh, expire, traversal restriction | `run-regression.luau` |
| Anti-abuse | W4 | Rate limit, sequence, malformed payload, context | `run-regression.luau` |
| Profile service | W5 | Load/save, session lock | `run-regression.luau` |
| Permadeath | W5 | Death state machine, archive idempotency | `run-regression.luau` |
| Class doctrine | W6 | Snapshot assembly, stat derivation | `run-regression.luau` |
| Trait incompatibility | W6 | Invalid stack rejection | `run-regression.luau` |
| Corruption bands | W6 | Threshold transitions, modifier application | `run-regression.luau` |
| **Matchmaking lifecycle** | W7 | **Dedup, allocate, confirm/abort handoff, lock, orphan, TTL** | **`MatchmakingService.spec.luau`** |
| **Dungeon lifecycle** | W7 | **9-phase FSM, player extract/death/disconnect, corruption deltas** | **`DungeonService.spec.luau`** |
| **Boss encounter** | W7 | **6-state FSM, phase auto-switch, wipe taxonomy, parry accuracy** | **`BossEncounter.spec.luau`** |
| **Cross-system smoke** | W8 | **Full chain (extract, boss clear, wipe, disconnect), idempotency** | **`Smoke.spec.luau`** |

## Rules

- `mise run test` must execute repo smoke plus deterministic regression checks.
- Tests should prefer pure rules modules and adapter-backed services over
  heavyweight controller mocks.
- Any new subsystem without tests must document why it cannot yet be tested.
- **No subsystem from W7 is considered "done" without regression coverage in W8.**

## Coverage Enforcement

After W8, the following are required for merge:

| Condition | Required |
|-----------|----------|
| New MatchmakingService API | Test in `MatchmakingService.spec.luau` |
| New DungeonService phase | Test in `DungeonService.spec.luau` |
| New BossEncounter state | Test in `BossEncounter.spec.luau` |
| Cross-system flow change | Test in `Smoke.spec.luau` |
| Reward tier change | Update `DungeonService.spec.luau` + `Smoke.spec.luau` |
| Corruption integration | Update `Smoke.spec.luau` |

## Command Reference

```bash
mise run format   # Format all .luau files
mise run lint     # Selene lint with --allow-warnings
mise run test     # Full regression suite (W2-W8)
```

## Regression Output Format

```
[test file] Regression: N passed, 0 failed
[W8] PR-029 regression: M passed, 0 failed
=== FULL REGRESSION SUITE PASSED ===
Total: X passed, 0 failed
```
