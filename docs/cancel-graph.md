# Cancel Graph

## Purpose

This graph defines the only legal cancel paths in pre-alpha combat. Anything not
listed here is illegal.

## Legal Paths

| From | To | Conditions |
|------|----|------------|
| `Startup` | `Feint` | Move is `feintable`; actor not rate-limited |
| `PreCommit` | `Feint` | Move is `feintable`; commit not crossed |
| `LateRecovery` | `Dodge` | Move is `dodgeCancelable`; cooldown and stamina valid |
| `ParryRecovery` | `Dodge` | Recovery progress meets threshold |
| `BlockRelease` | `Dodge` | Release recovery window is open |
| `Feint` | `Dodge` | Only if move definition allows follow-up dodge and anti-chain gate passes |

## Illegal Paths

| From | To | Reason |
|------|----|--------|
| `Active` | `Dodge` | Breaks commitment |
| `Commit` | `Dodge` | Breaks commitment |
| `DodgeRecovery` | `Dodge` | Infinite safety loop |
| `GuardBroken` | `Dodge` | Punish state must remain punishable |
| `Staggered` | `Dodge` | Hard stun cannot be bypassed |
| `Cooldown` | `Attack` | Queue only, no instant bypass |

## Governance Rules

- Cancel validity must be computed by shared/server rules, never ad hoc in
  controllers.
- Every rejected cancel emits a specific reason.
- Anti-chain rules may consume a cancel token or apply cooldown penalties.
- Heavy archetypes may open later cancel windows than light archetypes.
