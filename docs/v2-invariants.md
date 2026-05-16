# V2 Invariants

## Authority

- Server decides hit, parry, block, dodge, posture, stagger, guard break, death,
  save, reconnect, queue, and dungeon outcome truth.
- Client sends intent and renders prediction only.

## Data And Boundaries

- Shared modules remain pure.
- Move definitions are data-driven.
- Cancel legality is centralized.
- CombatTag is a shared governance state, not a UI-only flag.
- Persistence schema changes require migration and rollback notes.

## Scope

- No new content scale before gates pass.
- No traversal feature that bypasses tagged or punish states.
- No monetized revive.

## Delivery

- One primary subsystem per PR.
- Every PR includes rollback surface and validation notes.
- If a reviewer must read the entire repo to understand risk, the change is too large.
