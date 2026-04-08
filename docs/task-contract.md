# Task Contract

Every implementation task in this repo must be scoped before code changes start.

## Required Fields

- `Goal`: the technical target in one or two sentences
- `Allowed files`: exact files or directories that may change
- `Do not modify`: protected files or subsystems
- `Touched layers`: client, server, shared, data, UI
- `Constraints`: authority, persistence, gameplay, or content limits
- `Validation`: exact commands or checks to run
- `Return format`: what the assignee should report back

## Required Template

```text
Goal:
Allowed files:
Do not modify:
Touched layers:
Constraints:
Validation:
Return format:
```

## Example

```text
Goal:
Fix repo OS lint failure without changing movement design.

Allowed files:
- src/client/Controllers/MovementController.client.luau
- docs/dev-workflow.md

Do not modify:
- .cursor/rules/**
- src/server/**
- combat balance values

Touched layers:
- client
- docs

Constraints:
- no gameplay design changes
- no authority flow changes
- keep patch minimal

Validation:
- mise run lint
- mise run test

Return format:
- changed files
- validation run
- residual risks
```
