# Movement V2 Spec

## Purpose

Movement V2 defines grounded locomotion and dodge behavior that preserve combat
weight and cannot break duel governance.

## Principles

- Grounded movement exists to support combat spacing.
- Traversal must obey CombatTag and punish-state governance.
- Dodge is a combat-movement bridge, not a universal movement bypass.
- Server decides movement legality.

## Movement Layers

### Grounded Layer

The grounded layer is approved for pre-alpha and includes:

- `Idle`
- `Walk`
- `Sprint`
- `Strafe`
- `JumpSquat`
- `Airborne`
- `LandRecovery`
- `Slide`
- `Stunned`

### Traversal Layer

Traversal remains gated. Parkour, glide, wall-run, or other traversal abilities
may only exist behind governance hooks and must not bypass `CombatTag`.

## Locomotion Rules

- `Sprint` requires stamina and valid source state.
- `Strafe` is a deliberate facing tool and should preserve duel readability.
- `LandRecovery` is a real punishable state.
- `Stunned` overrides locomotion requests until cleared by server truth.

## Dodge Rules

- Dodge phases are `startup`, `iframe`, `travel`, `recovery`, `cooldown`.
- Dodge consumes stamina up front.
- Dodge is rejected from `guard_break`, hard stun, illegal cancel sources, and
  blocked movement states.
- Heavy archetypes may incur different dodge costs or cooldown penalties.

## Combat Coupling

- Movement systems must query current action and defense state before approving
  sprint, strafe, or dodge.
- `CombatTag` refresh suppresses free disengage and slows posture recovery.
- Traversal hooks must degrade or deny activation while tagged.

## Non-Goals

- No traversal content rollout.
- No mobility mechanics that let players exit punish states early.
- No animation-only movement state truth.
