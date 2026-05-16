# Combat V2 Spec

## Purpose

Combat V2 locks the authoritative duel grammar for HCLW pre-alpha. This spec
exists to remove ambiguity before kernel refactors land.

## Product Goals

- Readable duel states beat flashy animation chains.
- Posture is the central pressure resource.
- Feint is a mixup tool, not a free reset button.
- Dodge cancel is a tempo tool, not a universal escape.
- Server owns hit truth, defense truth, posture truth, death truth, and save truth.

## Non-Goals

- No ranked PvP tuning.
- No traversal abilities with combat exemptions.
- No weapon roster expansion beyond the locked pre-alpha slice.
- No client-authoritative hit confirm, parry confirm, or death resolution.

## Combat State Model

Every combatant is evaluated through four concurrent state domains:

1. `ActionGraph`
   Move phase and commitment state.
2. `DefenseState`
   Neutral, parry, block, dodge, stagger, guard break.
3. `PostureState`
   Current posture pool, recovery lock, break severity.
4. `CombatTag`
   Whether the actor is currently duel-governed.

## Action Graph Phases

All offensive actions must conform to this phase taxonomy:

| Phase | Meaning | Can Feint | Can Dodge Cancel | Notes |
|------|---------|-----------|------------------|-------|
| `Neutral` | No committed action | No | No | Entry state |
| `Startup` | Action announced but not committed | Yes | No | Readable windup |
| `PreCommit` | Final anticipation window | Yes | Conditional | Only if move definition allows |
| `Commit` | Commitment point crossed | No | No | Start of real risk |
| `Active` | Hit can resolve | No | No | Cannot be bypassed |
| `Recovery` | Early punishable recovery | No | Conditional | Must respect cancel graph |
| `LateRecovery` | Late punishable recovery | No | Conditional | Primary cancel window |
| `Exit` | Recovery finished, returns to neutral | No | No | No instant chain bypass |

## Move Definition Rules

Each move definition must be data-driven and include at minimum:

- `id`
- `weaponArchetype`
- `resourceCost`
- `phaseDurations`
- `feintWindow`
- `dodgeCancelWindow`
- `blockPressure`
- `postureDamage`
- `damageProfile`
- `tags`
- `commitPhase`

No controller or service may hardcode cancel legality for a move that can be
encoded in the definition.

## Defense Outcomes

The server-side defense resolver may only emit the following primary outcomes:

- `perfect_parry`
- `parry`
- `block`
- `clean_evade`
- `hit_taken`
- `guard_break`
- `stagger`
- `invalid_state`
- `illegal_cancel`
- `rate_limited`

All combat-facing systems must consume those outcomes instead of inventing local
variants.

## Parry Grammar

- Parry is a narrow timed state, never a hold shield.
- `perfect_parry` yields the highest posture swing and strongest punish window.
- `parry` yields defense success but smaller reward than `perfect_parry`.
- Missed parry may degrade into block only if the resolver says the block state
  was already active and legal.
- Whiffed parry must carry real posture or stamina risk.

## Block Grammar

- Block is the stable fallback defense, not a zero-risk answer.
- Blocking absorbs damage according to the move definition and block profile.
- Block pressure accumulates posture stress and can route to guard break.
- Holding block slows the actor and preserves duel readability.

## Dodge Grammar

- Dodge has explicit `startup`, `iframe`, `travel`, `recovery`, and `cooldown`.
- `clean_evade` only occurs when the authoritative dodge phase overlaps the
  legal evade window.
- Dodge from illegal source states is rejected with an auditable reason.
- Dodge cancel never bypasses `Commit` or `Active`.

## Feint Grammar

- Feint is only legal in `Startup` or `PreCommit`.
- Feint consumes stamina and triggers a micro-lockout.
- Feint cannot chain into infinite safety loops.
- After `Commit`, the move must resolve into `Active` and its recovery path.

## Posture Grammar

- Posture is the duel pressure resource shared across parry, block, dodge relief,
  hit taken, and guard break.
- Posture recovery is slowed or suspended by `CombatTag` and punish states.
- Guard break is a first-class punishment state, not just low posture.
- A readable duel should be explainable from the posture log alone.

## Readability Rules

- Every accepted or rejected input must have a concrete reason.
- Every exchange must be traceable with `sequenceNumber`, `clientTimestamp`,
  `serverTimestamp`, and `correlationId`.
- Heavy actions must feel heavier because of phase geometry and punish windows,
  not because of arbitrary damage inflation alone.

## Authority Rules

- Client sends intent only.
- Client may predict local phase feel and FX.
- Server decides hit validity, defense outcome, posture result, stagger, guard
  break, death transition, and persistence side effects.
- Shared modules remain pure and deterministic.

## Pre-Alpha Locked Slice

- 2 weapon archetypes for live testing
- 1 arena test slice
- 1 dungeon slice
- 1 boss with 2 phases

Combat V2 does not approve wider content scale until the Combat Gate is passed.
