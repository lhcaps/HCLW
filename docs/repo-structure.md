# Repo Structure

## Current Tree

```text
HCLW/
|-- .cursor/
|   `-- rules/
|-- .vscode/
|-- docs/
|-- Packages/
|-- src/
|   |-- client/
|   |   |-- Camera/
|   |   |-- Combat/
|   |   |-- Controllers/
|   |   |-- Input/
|   |   `-- UI/
|   |       `-- Debug/
|   |-- map/
|   |-- server/
|   |   |-- Combat/
|   |   |-- Data/
|   |   |-- Dungeon/
|   |   |-- Matchmaking/
|   |   |-- Services/
|   |   `-- Systems/
|   `-- shared/
|       |-- Combat/
|       |-- Config/
|       |-- Enums/
|       |-- Net/
|       |-- Protocol/
|       |-- Types/
|       `-- Utils/
|-- tests/
|-- .editorconfig
|-- .gitignore
|-- .stylua.toml
|-- default.project.json
|-- mise.toml
|-- README.md
|-- selene.toml
`-- wally.toml
```

## Ownership Boundaries

### `src/server`

Authoritative simulation only:

- combat truth
- movement legality
- future persistence and session truth
- future matchmaking and dungeon authority

### `src/client`

Local feel only:

- input capture
- prediction
- camera
- HUD and debug UI

### `src/shared`

Pure shared modules only:

- config data
- enums
- protocol and payload types
- pure helpers

No side effects belong in shared modules.

## Placeholder Areas

These folders exist on purpose but are not approved for content scaling yet:

- `src/server/Data`
- `src/server/Dungeon`
- `src/server/Matchmaking`
- `src/client/Camera`
- `src/client/Combat`
- `src/client/Input`
- `src/client/UI`

W0 keeps the tree ready. W1 decides what is `Keep`, `Keep+Expand`, `Rewrite`,
`Replace`, or `Legacy`.

## Naming Rules

| Type | Pattern | Example |
|------|---------|---------|
| Server service | `SomethingService.server.luau` | `CombatService.server.luau` |
| Server system | `SomethingSystem.server.luau` or state machine suffix | `PostureSystem.server.luau` |
| Client controller | `SomethingController.client.luau` | `MovementController.client.luau` |
| Shared config | `SomethingConfig.luau` | `MovementConfig.luau` |
| Shared types | `SomethingTypes.luau` | `CombatTypes.luau` |
| Specs | `*.spec.luau` | `Parry.spec.luau` |

## Generated and Local-Only Artifacts

- `Packages/`
- `sourcemap.json`
- `mise/`
- local archives such as `HCLW.zip`

These must stay ignored so the working tree stays reviewable.
