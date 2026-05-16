# Baseline S5

## Snapshot

This document captures the current repository baseline before full blueprint
alignment.

## What Exists

- W0 repo OS, tooling, Cursor rules, workflow docs
- Partial combat and movement shells in `src/server/Systems` and `src/server/Services`
- Shared config shells for combat, movement, weapons, class, lineage, and traits
- Placeholder `Data`, `Dungeon`, and `Matchmaking` areas
- Repo smoke checks via `tests/run-repo-checks.ps1`

## Strengths

- Central remote registry already exists
- Folder tree and naming rules are mostly stable
- There is enough combat and movement shell code to map rewrite scope cleanly

## Weaknesses

- W1 design docs were placeholders
- Combat logic is distributed and timeline-centric
- Tests are mostly mock-heavy and not part of the default test command
- Persistence, permadeath, queue, dungeon, corruption, and progression runtime do not exist

## Known Issues

- `mise run test` only runs repo smoke checks
- lint passes with many warnings
- current class and lineage canon does not match blueprint canon
- dungeon and data services are placeholders

## Baseline Behavior Assumptions

- Current code should be treated as a technical baseline, not gameplay canon
- Existing combat timing and cancel behavior are provisional and may be rewritten
- Future regression comparisons should use this document plus git history, not the
  placeholder W1 docs that existed before this baseline capture
