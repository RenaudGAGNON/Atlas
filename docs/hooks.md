# Hooks Atlas

Les hooks sont des scripts déterministes (le modèle ne peut pas les ignorer). Ils complètent `PolicyGate` et `ParametricGuardrails`.

## Config

`config/hooks.yml` ou `.atlas/hooks.yml` :

```yaml
hooks:
  - event: before_shell_execution
    matcher: { tool: shell }
    run: .atlas/hooks/block_destructive.sh
```

Le script reçoit du JSON sur stdin (`event`, `tool`, `params`) et peut répondre :

```json
{"decision":"allow"}
{"decision":"deny","reason":"..."}
{"decision":"modify","params":{}}
```

Un exit code non-zéro vaut `deny`.

## Événements V1

`session_start`, `session_end`, `pre_tool_use`, `post_tool_use`, `post_tool_use_failure`, `before_shell_execution`, `after_shell_execution`, `subagent_start`, `subagent_stop`, `before_escalate`, `after_escalate`.

## Privacy redaction (`pre_llm_call`)

Avant chaque appel provider, `Atlas::Runtime::PreLlmRedaction` masque PII / secrets selon `config/privacy.yml` (ou table BDD).

Après la réponse LLM, `PostLlmReveal` restaure uniquement les tokens **profile** (prénom/nom/alias) pour l’affichage UI / Discord / CLI. Les secrets restent masqués.

- **Fiche personnelle** (`profile.first_name` / `last_name` / `aliases`) : masque le nom même sans label « Prénom: » — préférer le store `db` pour ne pas committer l’identité
- Config UI : Operator SPA `#/privacy`
- API : `GET/PUT /v1/privacy`, `POST /v1/privacy/preview`
- Store : `file` (défaut) ou `db` ; override `ATLAS_PRIVACY_STORE`
- Seed : email, mobile, IBAN, noms/ville/adresse labellisés, clés API, Bearer, PEM, chemins `.env` / `.ssh`, …

Voir [EPIC-42](epics/EPIC-42-privacy.md).
