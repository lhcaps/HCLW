# PR Template

Use this template for every repo PR or patch review.

## Summary

What changed and why.

## Scope

- Primary subsystem:
- Secondary subsystem:
- Explicit non-goals:

## Dependencies

- Required before merge:
- Follow-up PRs:

## Risk

- Main risk:
- Blast radius:
- User-visible impact:

## Rollback Surface

- Files or modules to revert:
- Data or schema impact:
- Safe rollback path:

## Validation

```text
mise run format
mise run lint
mise run test
```

Add any extra subsystem-specific checks here.

## Reviewer Notes

- Invariants to verify first:
- Known gaps or tradeoffs:
