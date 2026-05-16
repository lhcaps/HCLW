# Posture Matrix

## Purpose

Posture is the central pressure ledger. This matrix locks how posture changes by
defense outcome.

| Event | Defender Posture | Attacker Posture | Notes |
|------|-------------------|------------------|-------|
| `perfect_parry` | Large relief | Large pressure | Creates strongest punish window |
| `parry` | Relief | Moderate pressure | Safer than whiff, weaker than perfect |
| `block` | Pressure gained | Minor pressure or none | Depends on move block pressure |
| `clean_evade` | Small relief | None | Tempo reset, not full posture reset |
| `hit_taken` | Pressure gained | None | May route to stagger |
| `guard_break` | Zero then locked | Advantage retained | Opens punish window |
| `stagger_recovery` | Recover to configured floor | None | Controlled recovery only |

## Rules

- Posture recovery is delayed after recent pressure.
- Tagged actors recover posture slower than untagged actors.
- Guard break and stagger have distinct durations and recovery floors.
- Posture events must be logged with before and after values.
