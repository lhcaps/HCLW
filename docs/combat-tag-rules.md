# Combat Tag Rules

## Purpose

CombatTag is the shared duel governance state. It exists to stop disengage abuse
and future traversal exploits.

## Lifecycle

- `enter`: actor deals or receives meaningful combat interaction
- `refresh`: actor participates in another valid combat interaction before tag expiry
- `exit`: tag timer expires with no qualifying refresh

## Effects While Tagged

- posture recovery penalty is applied
- traversal deployment is denied or heavily penalized
- disengage tools cannot override punish states
- telemetry keeps the last opposing actor ids for dispute review

## Required Fields

- `enteredAt`
- `expiresAt`
- `lastRefreshAt`
- `sourceCharacterId`
- `opponentCharacterIds`
- `refreshCount`

## Rules

- Tag timing is authoritative on the server.
- Movement and persistence systems may read CombatTag, but only the governance
  module may write it.
- Traversal systems must query CombatTag before activation.
