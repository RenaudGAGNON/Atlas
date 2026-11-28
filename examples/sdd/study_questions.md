# Study questionnaire (SDD Stage 1a)

Filled by the **architect** agent (`draft_study`), answered by the **human** gate (`answer_study`).

## Context (agent)

- **Brief** (verbatim or summarized):
- **Sources** (Linear / Discord / web):
- **Hypotheses** (explicit, marked as such):

## Questions for the user

Answer every question. Use `N/A` only when truly not applicable.

| ID | Question | Why it matters |
|----|----------|----------------|
| Q1 | Who are the primary actors / users? | Functional solution |
| Q2 | What is the single primary outcome of success? | Impact metrics |
| Q3 | What is explicitly **out of scope**? | Non-scope |
| Q4 | Hard constraints (time, stack, compliance, PII, budget)? | ADR decisions |
| Q5 | Which existing systems must we integrate with? | Architecture |
| Q6 | What must remain human-approved (HITL)? | Safety / adoption |
| Q7 | How will we measure impact (not just delivery)? | Observability |
| Q8 | Demo / UAT definition of done? | Stage 6 |

## Expected human payload

```json
{
  "approved": true,
  "answers": {
    "Q1": "...",
    "Q2": "...",
    "Q3": "...",
    "Q4": "...",
    "Q5": "...",
    "Q6": "...",
    "Q7": "...",
    "Q8": "..."
  },
  "constraints": [],
  "non_scope": [],
  "impact_metrics": []
}
```
