# EPIC-42 — Privacy redaction (pre_llm_call)

**Statut** : Done P3-slice — 2026-08-22

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-34](EPIC-34-hooks.md), [EPIC-19](EPIC-19-admin-graphviz.md), [EPIC-01](EPIC-01-runtime.md) |
| **Gems** | `atlas-runtime`, `atlas-supervisor`, `atlas-admin` |

## Objectif

Réduire la fuite de données vers les providers LLM via un hook **`pre_llm_call`** déterministe : règles de redaction (PII, secrets applicatifs, infos système) configurables, persistées en **fichier** ou **BDD**, éditables depuis l’Operator UI.

## Flux

```text
RunTurn.call_llm_inner
  → PreLlmRedaction (privacy rules)
  → plugin hooks (caveman, …)
  → LLM provider
  → PostLlmReveal (profile tokens only → display)
```

## Périmètre livré

- `config/privacy.yml` — seed de règles (email, mobile, IBAN, DOB, secrets, clés privées, …) + `profile` (prénom/nom/alias)
- `PrivacyRuleStore` — backend `file` | `db` (seed auto si table vide) ; `profile_json` en BDD
- `PrivacyProfile` — règles synthétiques whole-word pour l’identité opérateur + `reveal_map`
- `PostLlmReveal` — restaure prénom/nom/alias dans la réponse affichée (pas les secrets)
- `RedactMessages` + `PreLlmRedaction` branché dans `Atlas::Boot` avant les plugins
- Operator API `GET/PUT /v1/privacy` + page SPA **Privacy** (fiche personnelle + règles)
- Reload via `POST /v1/system/reload` (`kind: privacy` ou `config`)

## Hors scope

- Chiffrement at-rest Postgres
- Classification mémoire `secret`
- Provider local-only (Ollama)
- Redaction des logs / audit payloads (suivi possible)

## Critères d'acceptation

- Message contenant un email / IBAN / `sk-…` → contenu masqué avant `complete`
- Rules désactivables depuis l’UI ; save fichier ou BDD selon `store`
- Specs runtime + admin verts sans secrets réels
