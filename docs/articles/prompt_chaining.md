---
title: "Au-delà des chaînes de prompts : orchestrer des agents avec des DAG YAML"
visibility: public
created_at: 2026-08-27
link: https://github.com/RenaudGAGNON/Atlas
short_description: Du prompt chaining au DAG YAML — Compass v1, Atlas v2
languages: ruby
technologies: yaml, llm, temporal, langgraph, atlas
duration: 1j
stars: 0
last_commit: 2026-08-27
public: Développeurs, Architectes, Lead tech
author: Renaud Gagnon
abstract: "Quand la topologie est connue, le routing ne devrait pas consommer de tokens. De la chaîne de prompts impérative au DAG YAML versionné — retour d'expérience Compass v1 (Temporal, GitLab MR) et Atlas v2 (Agent OS Ruby, hooks, Teams)."
tags: prompt-chaining, agents, atlas, yaml, orchestration, llm, langgraph, temporal
---

# Au-delà des chaînes de prompts : orchestrer des agents avec des DAG YAML

*Quand la topologie est connue, le routing ne devrait pas consommer de tokens.*

---

J'avais un pipeline « corriger une issue GitHub » en cinq appels LLM en série. Ça marchait — jusqu'au jour où le modèle a proposé un patch sans avoir indexé le repo, et où un redémarrage à minuit m'a obligé à tout refaire.

Anthropic appelle ça du **prompt chaining** et recommande d'en partir. Ils ont raison : c'est le bon point de départ. Mais il existe un moment où la séquence n'est plus une chaîne de strings : c'est un **graphe**, avec du git, une review, un cleanup garanti, et des gates que le modèle ne peut pas contourner.

J'ai appris ça en deux temps. D'abord **Compass** (v1) — orchestration MR GitLab, Temporal, catalogue en base. Puis **Atlas** (v2) — Agent OS Ruby, DAG YAML versionnés, contraintes différentes. Cet article raconte la bascule, pas deux projets parallèles.

![Schéma : du prompt chaining au DAG YAML — topologie déclarée, routing sans tokens, hooks et policy gates](/images/prompt_chaining_fr.png)

*Vue d'ensemble — les principes développés dans cet article.*

---

## Ce qu'Anthropic appelle « prompt chaining » — et où ça s'arrête

Dans [Building Effective Agents](https://www.anthropic.com/engineering/building-effective-agents), Anthropic décrit le prompt chaining comme une décomposition en étapes séquentielles, où chaque appel LLM traite la sortie du précédent. On peut ajouter des **gates programmatiques** entre les steps pour vérifier qu'on est toujours sur les rails.

C'est solide. C'est simple. C'est exactement ce qu'il faut quand :

- la tâche se découpe en 2–3 sous-tâches claires ;
- la logique change souvent (prototype) ;
- il n'y a pas d'outils externes critiques (git, filesystem, API).

Les limites apparaissent vite en production :

- **Propagation d'erreurs** — si l'étape 2 hallucine, l'étape 3 traite du garbage (GIGO).
- **Pas de modèle graphe** — parallélisme, branches conditionnelles, cleanup systématique (`finally`) : tout devient du code ad hoc.
- **Orchestration mélangée à la logique métier** — le Python qui enchaîne les prompts finit aussi par cloner le repo, gérer les retries, logger les étapes…
- **Pas de persistance native** — un crash à l'étape 4, et c'est reparti de zéro.

Voici à quoi ressemble le même workflow en prompt chain impératif :

```python
outline = llm("Analyze issue #{issue_id}")
draft = llm(f"Implement based on:\n{outline}")
review = llm(f"Review this diff:\n{draft}")
# Où est le clone ? La branche ? L'index codebase ?
# Qui reprend si review échoue deux fois ?
# Qui nettoie le workdir temporaire ?
```

Anthropic distingue d'ailleurs deux mondes :

- **Workflows** — LLM et outils suivent des chemins prédéfinis ;
- **Agents** — le modèle décide dynamiquement de ses prochaines actions.

```mermaid
flowchart TB
    subgraph Workflows["Workflows (chemin prédéfini)"]
        W1[Step 1] --> W2[Step 2] --> W3[Step 3]
    end
    subgraph Agents["Agents (routing dynamique)"]
        A1[LLM] -->|choisit| A2[Tool A]
        A1 -->|choisit| A3[Tool B]
        A1 -->|choisit| A4[Stop]
    end
    Q["Qui contrôle le flux entre les grandes étapes ?"]
    Q --> Workflows
    Q --> Agents
```

La question n'est pas « workflow *ou* agent ». C'est : **qui contrôle le flux entre les grandes étapes ?** Le modèle, le code impératif, ou un graphe déclaré ?

---

## Le spectre des alternatives en 2026

Le paysage a mûri. On ne choisit plus entre « une chaîne de prompts » et « un agent autonome » — on choisit **où placer le contrôle**.

| Approche | Définition du flux | Routing | Meilleur pour | Limite principale |
|----------|-------------------|---------|---------------|-------------------|
| **Prompt chain** | Séquence en code | Implicite | Prototypage rapide | Pas de graphe, reprise fragile |
| **LangGraph** | Graphe Python (`StateGraph`) | Code + conditions | Prod complexe, HITL, cycles | Tout est code, courbe d'apprentissage |
| **CrewAI** | Rôles + goals | Process modes | Prototype « équipe humaine » | Routing fin, durabilité limitée |
| **Microsoft Conductor** | YAML + agents | Jinja2, **0 token** | Pipelines review/research | Écosystème MS |
| **Temporal + steps** | Catalogue DB + moteur durable | Envelope déterministe | Workflows heures/jours, entreprise | Stack lourde, ops Temporal |
| **Atlas (v2)** | YAML DAG + Teams | `depends_on`, `when`, `on_reject` | Agent OS Ruby, steps tool/agent/human | Écosystème Ruby |

```mermaid
flowchart LR
    subgraph Prototype["Prototypage"]
        PC[Prompt chain]
    end
    subgraph Declaratif["Infra-as-code"]
        LG[LangGraph]
        MC[Conductor YAML]
        AT[Atlas YAML DAG]
    end
    subgraph Entreprise["Durabilité entreprise"]
        TMP[Temporal + catalogue DB]
    end
    PC -->|"4e type de step"| Declaratif
    Declaratif -->|"heures / jours / HITL"| TMP
```

Une convergence se dessine : les workflows multi-agents deviennent de l'**infra-as-code** — versionnés, diffables, revus en PR. [Microsoft Conductor](https://opensource.microsoft.com/blog/2026/05/14/conductor-deterministic-orchestration-for-multi-agent-ai-workflows/) le dit explicitement : « le routing ne consomme zéro tokens, la topologie est déclarée, pas découverte au runtime ».

---

## De v1 à v2 : Compass puis Atlas

Plutôt que deux codebases à comparer, voici une seule trajectoire — deux réponses à deux contextes.

### Compass v1 — le bon outil pour un use case précis

Compass (v1) visait l'orchestration **MR GitLab en entreprise** : webhooks, idempotence, durabilité multi-jours, admin pour les ops.

Trois couches :

| Couche | Rôle |
|--------|------|
| **Control plane** | Triggers, catalogue workflows, API admin |
| **Orchestration durable** | Enchaînement déterministe, retries, timeouts (Temporal) |
| **Execution plane** | Git, sandbox, agent LLM |

Chaque pipeline était découpé en **segments** :

| Segment | Rôle typique |
|---------|--------------|
| `before` | Sandbox, clone, collecte contexte |
| `agent` | LLM / agent de review ou d'implémentation |
| `after` | Publication GitLab, git push, teardown |

La règle d'architecture : **le runtime agent (LLM, tools, MCP) vit hors du code de workflow déterministe**. Le moteur orchestre ; il ne raisonne pas.

Compass tenait la route pour son use case : workflows déclenchés par webhook, durée variable, conversations multi-tours avec attente humaine, idempotence stricte. Temporal était le bon choix.

### Atlas v2 — nouvelles contraintes, même intuition

Atlas repart des mêmes principes avec un contexte différent :

| | **Compass v1** | **Atlas v2** |
|---|----------------|--------------|
| **Cible** | Bots MR GitLab, org fixe | Agent OS généraliste, local-first |
| **Définition workflow** | Catalogue PostgreSQL + admin Vue | Fichiers YAML en Git |
| **Durabilité** | Temporal (crash, pause multi-jours) | Missions + checkpoints (SQLite/Postgres) |
| **Surface** | Webhooks + admin web | CLI, gateway Discord, MCP |
| **Guards** | `.guard(state)` par step Ruby | `when:`, `on_reject`, hooks transverses |
| **Infra requise** | Rails + Temporal + worker | Ruby + Docker optionnel |

Ce qui **ne change pas** entre v1 et v2 :

- Topologie fixe, routing sans LLM entre les steps.
- Segments before/agent/after → tool/agent/human.
- Control plane séparé de l'execution plane.
- Cleanup garanti, guards, programmatic checks.

Ce qui **change** : Atlas privilégie le **YAML-as-code** (PR, diff, relecture) plutôt qu'un catalogue éditable en admin ; une stack plus légère sans Temporal ; des Teams réutilisables (`dev`, `marketing`, `personal`) plutôt qu'un pipeline par produit.

```mermaid
flowchart TB
    subgraph Compass_v1["Compass v1"]
        CP[Control plane] --> T[Temporal]
        T --> B[before: sandbox / clone]
        T --> AG[agent: LLM + tools]
        T --> AF[after: push / teardown]
    end
    subgraph Atlas_v2["Atlas v2"]
        CLI[atlas-cli] --> WF[atlas-workflow YAML DAG]
        WF --> RT[atlas-runtime FSM]
        RT --> TOOL[type: tool]
        RT --> AGENT[type: agent]
        RT --> HUMAN[type: human]
    end
```

---

## Le modèle Atlas : un DAG YAML avec trois types de steps

Le workflow `code_issue` illustre le pattern v2 :

```yaml
workflow:
  id: code_issue
  team: dev
  inputs:
    issue_id: string
    repo_url: string
    branch_prefix: string
  steps:
    - id: workdir
      type: tool
      handler: fs.create_temp_workdir
    - id: clone
      type: tool
      depends_on: [workdir]
      handler: git.clone
    - id: branch
      type: tool
      depends_on: [clone]
      handler: git.create_branch
    - id: index
      type: tool
      depends_on: [branch]
      handler: codegraph.index
    - id: implement
      type: agent
      depends_on: [index]
      role: developer
      inputs: [issue, codebase, graphs]
      outputs:
        section: artifacts
    - id: review
      type: agent
      depends_on: [implement]
      role: reviewer
      on_reject:
        retry: implement
        max: 2
    - id: push
      type: tool
      depends_on: [review]
      handler: git.push_commits
    - id: cleanup
      type: tool
      depends_on: [push]
      handler: fs.remove_workdir
      always: true
```

```mermaid
flowchart LR
    workdir[workdir<br/>tool] --> clone[clone<br/>tool]
    clone --> branch[branch<br/>tool]
    branch --> index[index<br/>tool]
    index --> implement[implement<br/>agent]
    implement --> review[review<br/>agent]
    review -->|approved| push[push<br/>tool]
    push --> cleanup[cleanup<br/>always]
    review -->|"on_reject max 2"| implement
    style implement fill:#4a9,color:#fff
    style review fill:#4a9,color:#fff
    style cleanup fill:#666,color:#fff
```

Quatre idées importantes :

**1. Trois types de steps = trois segments v1**

- `type: tool` — handlers déterministes (`git.clone`, `codegraph.index`). Ce ne sont *pas* des tools LLM. Équivalent du segment `before` / `after`.
- `type: agent` — boucle FSM avec les 9 core tools. Équivalent du segment `agent`.
- `type: human` — pause explicite, déclenchée par condition.

**2. Le routing est gratuit**

`depends_on`, `when`, `on_reject` : le moteur décide du prochain step sans appeler le LLM. Seuls les steps `agent` consomment des tokens.

**3. Les boucles sont déclarées**

`on_reject: retry: implement, max: 2` — en v1, ça passait par un guard ou un modifier en Ruby ; en v2, c'est une ligne YAML.

**4. Le cleanup est garanti**

`always: true` sur `cleanup` — même intention que le teardown systématique du segment `after` en v1.

```bash
ATLAS_INPUT_ISSUE_ID=42 \
ATLAS_INPUT_REPO_URL="$REPO" \
ATLAS_INPUT_BRANCH_PREFIX=issue/ \
./bin/atlas workflow run examples/workflows/code_issue.yml --team dev
```

Le YAML va plus loin qu'une chaîne linéaire. Dans `gmail_triage.yml`, connect → fetch → filter (tools déterministes) précèdent un agent de classification, puis une step `human` n'apparaît que si nécessaire :

```yaml
- id: user_actions
  type: human
  depends_on: [triage]
  when: decisions.needs_user_action
  prompt: "Choose action for each ambiguous mail"
```

```mermaid
flowchart LR
    connect[connect<br/>tool] --> fetch[fetch<br/>tool]
    fetch --> filter[filter<br/>tool]
    filter --> triage[triage<br/>agent]
    triage -->|needs_user_action| human[human<br/>step]
    triage -->|auto| done[done]
    style filter fill:#666,color:#fff
    style human fill:#c90,color:#fff
```

Les deux logiques coexistent ici sans se concurrencer : le filter heuristique et le routing `when:` ne consomment aucun token ; l'agent ne reçoit qu'un batch déjà réduit — dans l'esprit du prompt chaining, une tâche plus petite et plus ciblée. Le moteur enchaîne les morceaux ; le LLM ne raisonne que là où c'est ambigu.

En v1, les conversations longues avec attente humaine passaient par un orchestrateur dédié qui spawnait des pipelines en arrière-plan. Le [deuxième article de la série](checkpoints_human_steps.md) détaille checkpoints, `mission approve` et reprise après crash.

---

## Deux niveaux de contrôle — et le rôle des hooks

C'est le point que beaucoup de comparaisons « YAML vs LangGraph » ratent.

**Niveau workflow (déterministe)** — le DAG contrôle *entre* les steps :

```text
workdir → clone → branch → index → implement → review → push → cleanup
```

**Niveau agent (LLM)** — le runtime contrôle *pendant* un step `agent` :

```text
prompt → tool calls → évaluation → stop ou continue
```

```mermaid
flowchart TB
    subgraph N1["Niveau workflow — déterministe, 0 token"]
        W1[workdir] --> W2[clone] --> W3[index] --> W4[implement]
        W4 --> W5[review] --> W6[push] --> W7[cleanup]
    end
    subgraph N2["Niveau agent — LLM, tokens"]
        A1[prompt] --> A2[tool calls]
        A2 --> A3[évaluation]
        A3 -->|continue| A2
        A3 -->|stop| A4[fin step]
    end
    W4 -.-> N2
    W5 -.-> N2
```

Un step `type: agent` reste une boucle LLM. Le YAML ne remplace pas l'agent — il **cadre** où et quand l'agent intervient.

Et à l'intérieur de chaque tool call, Atlas enchaîne une pipeline non contournable :

```text
pre_hook → guardrails → PolicyGate → execute → post_hook
```

```mermaid
flowchart LR
    H1[pre_hook] --> H2[ParametricGuardrails] --> H3[PolicyGate]
    H3 -->|allow| H4[execute]
    H3 -->|deny| H5[blocked]
    H3 -->|require_approval| H6[human gate]
    H4 --> H7[post_hook]
    style H3 fill:#c33,color:#fff
    style H2 fill:#666,color:#fff
```

- **PolicyGate** — gouvernance fail-closed : `allow` / `deny` / `require_approval` par capability.
- **ParametricGuardrails** — garde-fous config-driven, zéro token.
- **Hooks** — scripts déterministes que le modèle ne peut pas ignorer.

Exemple dans `config/hooks.yml` :

```yaml
hooks:
  - event: before_shell_execution
    matcher: { tool: shell }
    run: .atlas/hooks/block_destructive.sh
```

Le script reçoit du JSON sur stdin et répond `allow`, `deny`, ou `modify`. Un exit code non-zéro vaut deny.

C'est exactement ce qu'Anthropic appelle des « programmatic checks ». En v1, c'était des guards par step (`.guard(state)`). En v2, Atlas combine guards **transverses** (hooks/policy) et **locaux au graphe** (`when:`, `on_reject`).

| Mécanisme | Compass v1 | Atlas v2 |
|-----------|------------|----------|
| Skip step si condition | `.guard(state)` | `when: decisions.needs_user_action` |
| Retry boucle review | Guard / modifier step | `on_reject: retry: implement, max: 2` |
| Bloquer commande shell | Sandbox + guard step | Hook `before_shell_execution` + PolicyGate |
| Cleanup garanti | Segment `after` + lifecycle ensure | `always: true` |

Le workflow YAML dit *où* on va. Les hooks et la policy disent *ce que l'agent a le droit de faire* en chemin.

---

## Mapping concret : prompt chain → YAML DAG

| Prompt chain (impératif) | Atlas v2 (YAML) | Compass v1 (équivalent) |
|--------------------------|-----------------|-------------------------|
| `step1(); step2()` | `depends_on: [step1]` | Step ordonné en catalogue |
| `if needs_human: input()` | `type: human`, `when: condition` | Wait + spawn pipeline |
| `while review_failed: retry()` | `on_reject: retry: implement, max: 2` | Guard + re-planification |
| `try/finally: cleanup()` | `always: true` | Segment `after` + ensure |
| Appel tool dans le prompt | `type: tool`, `handler: git.clone` | Step Git déterministe |
| System prompt par rôle | `team: dev`, `role: developer` | Config agent + envelope |
| `if destructive_cmd: abort()` | hook `before_shell_execution` | Guard + sandbox |

---

## Quand rester en prompt chain — et quand monter en v1 ou v2

Pas de dogmatisme.

```mermaid
flowchart TD
    START{Début} --> Q1{2-3 appels LLM<br/>sans outils externes ?}
    Q1 -->|oui| PC[Restez en prompt chain]
    Q1 -->|non| Q2{4e type de step<br/>tool / human / branche ?}
    Q2 -->|oui| Q3{Webhooks enterprise<br/>workflows multi-jours ?}
    Q3 -->|oui| V1[Compass v1 / Temporal]
    Q3 -->|non| V2[Atlas v2 / YAML DAG]
    style PC fill:#4a9,color:#fff
    style V1 fill:#666,color:#fff
    style V2 fill:#666,color:#fff
```

**Restez en prompt chain** si 2–3 appels LLM suffisent, sans outils externes, sans reprise.

**Passez à un moteur déclaratif (v1 ou v2)** quand vous ajoutez un 4ᵉ type de step : tool déterministe, humain, branche conditionnelle.

**Choisissez v1 (Compass-style)** si :

- webhooks enterprise, idempotence stricte ;
- workflows heures/jours, approbation humaine différée ;
- équipe ops qui édite les pipelines via admin, pas via Git.

**Choisissez v2 (Atlas)** si :

- workflows versionnés en PR, CLI-first ;
- Agent OS généraliste (Teams, MCP, gateway) ;
- stack légère, pas d'ops Temporal.

Dans tous les cas : **gardez le LLM hors du routeur**.

---

## Conclusion

1. Le prompt chaining reste le bon départ. Anthropic a raison.
2. Les workflows agents matures convergent vers des graphes déclaratifs où le routing entre steps ne passe pas par le LLM.
3. Compass v1 → Atlas v2, c'est la même leçon deux fois : segments before/agent/after, control plane séparé, guards et cleanup garantis — avec des contraintes différentes selon le contexte.
4. Atlas v2 combine YAML DAG + Teams + hooks/policy transverses pour un agent OS local-first.

Prochain article : **mesurer et améliorer** — benchmark harness, session reflection, staging promotion ([`checkpoints_human_steps.md`](checkpoints_human_steps.md) couvre checkpoints et étapes humaines).

---

**Ressources :**

- [Anthropic — Building Effective Agents](https://www.anthropic.com/engineering/building-effective-agents)
- [Microsoft Conductor](https://opensource.microsoft.com/blog/2026/05/14/conductor-deterministic-orchestration-for-multi-agent-ai-workflows/)
