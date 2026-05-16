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
|   |   |-- Persistence/
|   |   |-- Progression/
|   |   |-- Services/
|   |   `-- Systems/
|   `-- shared/
|       |-- Combat/
|       |-- Config/
|       |-- Dungeon/
|       |-- Enums/
|       |-- Matchmaking/
|       |-- Net/
|       |-- Persistence/
|       |-- Protocol/
|       |-- Progression/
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
- progression assembly, corruption, and death orchestration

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

- `src/client/Camera`
- `src/client/Combat`
- `src/client/Input`
- `src/client/UI`

`src/server/Data`, `src/server/Persistence`, `src/server/Matchmaking`,
`src/server/Dungeon`, `src/server/Progression`, `src/shared/Persistence`,
`src/shared/Progression`, `src/shared/Matchmaking`, and `src/shared/Dungeon`
now contain blueprint-aligned service and schema shells. They are approved for
kernel and systems work, not broad content scale.

## Naming Rules

| Type | Pattern | Example |
|------|---------|---------|
| Server bootstrap | `Something.server.luau` | `Bootstrap.server.luau` |
| Server service/system module | `Something.luau` | `CombatService.luau` |
| Client bootstrap | `Something.client.luau` | `ClientBootstrap.client.luau` |
| Client controller module | `Something.luau` | `MovementController.luau` |
| Shared config | `SomethingConfig.luau` | `MovementConfig.luau` |
| Shared types | `SomethingTypes.luau` | `CombatTypes.luau` |
| Specs | `*.spec.luau` | `Parry.spec.luau` |

## Generated and Local-Only Artifacts

- `Packages/`
- `sourcemap.json`
- `mise/`
- local archives such as `HCLW.zip`

These must stay ignored so the working tree stays reviewable.
