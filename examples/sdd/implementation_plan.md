# Implementation plan (EPICs / US)

Produced by `draft_plan`, validated by human `validate_plan`, then executed by `implement`.

Prefer Linear EPICs → User Stories with measurable AC. If Linear is unavailable, keep this markdown and sync later.

## Waves

| Wave | EPIC | Goal | Depends on |
|------|------|------|------------|
| W0 | E0 conformity / PII / audit skeleton | | — |
| W1 | Critical path | | W0 |
| W2 | Adoption / UX gate | | W1 |
| W3 | Quality: audit + obs + eval | | parallel with W1–W2 |

## User stories (template)

```text
US-XX — <title>
EPIC: E-n
AC:
  - [ ] …
Audit: linked AC in tests/test_functional_audit.py (or equivalent)
```

## Doc updates expected during execution

- `docs/site/fonctionnel/` — métier
- `docs/site/technique/` — solution technique / archi
- README audit section with exact command

## Expected human payload

```json
{
  "approved": true,
  "feedback": "optional re-ordering or cut scope"
}
```
