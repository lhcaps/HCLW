# Developer Workflow Guide

## Goal

W0 exists to keep the repository deterministic and reviewable before kernel work
scales. Every local setup should run the same commands, use the same tool
versions, and hit the same guardrails.

## Required Tools

- [mise](https://mise.jdx.dev/)
- [Rojo](https://rojo.space/)
- [Luau LSP](https://github.com/JohnnyMorganz/luau-lsp)
- Luau LSP Companion plugin in Studio
- Roblox Studio
- Git

## First-Time Setup

```bash
mise install
mise run install
mise run sourcemap
mise run test
```

## Daily Command Loop

```bash
mise run format
mise run lint
mise run test
mise run serve
```

Run `mise run sourcemap` again whenever the Rojo tree changes.

At W0, `mise run test` is a repo smoke suite. It verifies structure, workflow
artifacts, and git/tooling setup. It does not replace subsystem simulation tests.

## Editor Setup

The repo ships with:

- `.vscode/settings.json` for Luau formatting on save
- `.vscode/extensions.json` for the minimum recommended extensions

In Studio, enable the Luau LSP Companion plugin before relying on intellisense.

## Git Posture

- Keep changes patch-sized.
- One subsystem per branch or PR.
- Do not mix repo OS work with gameplay design changes.
- Record validation and rollback notes in the PR description.

Use the task and PR templates in:

- [docs/task-contract.md](docs/task-contract.md)
- [docs/pr-template.md](docs/pr-template.md)
- [docs/review-checklist.md](docs/review-checklist.md)

## File Naming Rules

| Type | Pattern | Example |
|------|---------|---------|
| Server service | `SomethingService.server.luau` | `CombatService.server.luau` |
| Client controller | `SomethingController.client.luau` | `MovementController.client.luau` |
| Shared config | `SomethingConfig.luau` | `CombatConfig.luau` |
| Shared types | `SomethingTypes.luau` | `MovementTypes.luau` |
| Tests | `*.spec.luau` or repo smoke scripts in `tests/` | `Parry.spec.luau` |

## Sourcemap Notes

Rojo maps filesystem modules into the DataModel. `sourcemap.json` exists only to
help tooling and should stay generated, not hand-edited.

Examples:

```text
src/shared/Types/init.luau -> ReplicatedStorage.Shared.Types.init
src/server/Services/CombatService.server.luau -> ServerScriptService.Server.CombatService
```

## Troubleshooting

### Intellisense looks wrong

1. Run `mise run sourcemap`.
2. Reload the editor window.
3. Confirm Luau LSP Companion is enabled in Studio.

### Rojo is not syncing

1. Run `mise run serve`.
2. Confirm `default.project.json` still matches the folder tree.
3. Reconnect Studio to Rojo.

### Repo checks fail

1. Run `mise run format`.
2. Run `mise run lint`.
3. Run `mise run test`.
4. Fix repo OS issues before touching gameplay logic.
