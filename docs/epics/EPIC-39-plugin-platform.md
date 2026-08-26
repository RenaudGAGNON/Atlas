# EPIC-39 — Plugin platform (canaux, boot, obs multi-niveaux)

**Statut** : Done P3-slice — 2026-08-21

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Durée estimée** | 1,5–2 semaines |
| **Dépend de** | [EPIC-11](EPIC-11-discord.md), [EPIC-12](EPIC-12-plugins.md), [EPIC-27](EPIC-27-policy-gate.md), [EPIC-34](EPIC-34-hooks.md), [EPIC-37](EPIC-37-guardrails.md), [EPIC-38](EPIC-38-tracing.md) |
| **Gems** | `atlas-ports`, `atlas-plugins`, `atlas-gateway`, `atlas-tools`, `atlas-runtime`, `atlas-mcp`, `atlas-context`, `atlas-cli`, `atlas-supervisor` |

## Objectif

Mettre en place la **plateforme d’extension** Atlas : contrats, discovery, boot unifié, sécurité non contournable, et observabilité multi-niveaux — **sans** livrer Telegram / Slack / Teams / WhatsApp.

Après cet epic, ajouter un canal = gem `atlas-gateway-<name>` (ou entrée `gateway:` dans `plugin.yaml`) qui implémente les ports ; le core ne change plus.

## Périmètre livré

### Ports gateway
- `Atlas::Ports::ChannelAdapter` + `ChannelAuth` (+ RBS)
- `DiscordAdapter` / `PairingPolicy` conformes
- `FakeChannelAdapter` + specs `StartGateway` sans Discord
- Logs `StartGateway` génériques (`[atlas-gateway]`)

### Boot unifié
- `Atlas::Boot.for(surface:)` — plugins → tools → MCP → roles → policy/hooks
- Branché : gateway Bootstrap, `atlas chat`, `RunWorkflow`

### Manifest & registration
- `plugin.yaml` : `tools` / `skills` / `mcp` / `gateway` / `capabilities`
- `Plugins::Registrar` — retire les tools dont les caps dépassent `capabilities:` déclarées
- `SkillCatalog.extra_roots` pour skills plugins

### Hooks unifiés
- `Tools::CompositeHookRunner` (scripts YAML puis plugin hooks)
- Défaut dans `Tools::Boot` et `Atlas::Boot`

### Sécurité
- Gateway surface = `CapabilityContext.gateway`
- Chaîne hooks → guardrails → PolicyGate inchangée
- Specs deny tool hors capabilities plugin

### Observabilité
- Spans `session` / `turn` / `llm_round` / `tool`
- `atlas trace session --kind`
- Port stub `SpanExporter` + `NoopSpanExporter`

### Docs
- [docs/plugins.md](../plugins.md)

## Hors scope (inchangé)

| Sujet | Suite |
|-------|--------|
| Telegram / Slack / Teams / WhatsApp / voice | Gems `atlas-gateway-*` |
| Export OpenTelemetry réel | Backlog obs |
| Marketplace / Ruby::Box | — |

## Références

- [docs/plugins.md](../plugins.md)
- [docs/hooks.md](../hooks.md)
