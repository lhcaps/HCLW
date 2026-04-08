# Review Checklist

Review invariants before style.

## Required Checks

- Run `mise run format`
- Run `mise run lint`
- Run `mise run test`
- Confirm touched files match the stated scope
- Confirm only one primary subsystem is being changed
- Confirm rollback surface is described

## Authority Checks

- Server still owns combat truth
- Server still owns save and death truth
- Client changes are prediction or presentation only
- Shared modules stay side-effect free

## Repo OS Checks

- Tree still matches `docs/repo-structure.md`
- Workflow docs still match actual commands
- Generated artifacts remain ignored
- New files follow naming rules

## Merge Posture

- If a reviewer needs the whole repo to understand risk, the PR is too large
- If rollback is unclear, do not merge
- If invariants drift, stop and rescope
