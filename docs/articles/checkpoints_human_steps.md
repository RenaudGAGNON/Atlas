---
title: "Workflows agents en production : checkpoints, étapes humaines et reprise après échec"
visibility: public
created_at: 2026-09-01
link: https://github.com/RenaudGAGNON/Atlas
short_description: Missions, blackboard, checkpoints et HITL — Compass v1, Atlas v2
languages: ruby
technologies: yaml, llm, temporal, atlas, sqlite, postgres
duration: 1j
stars: 0
last_commit: 2026-09-01
public: Développeurs, Architectes, Lead tech
author: Renaud Gagnon
abstract: "L'article 1 posait où le LLM intervient. Celui-ci répond à : crash à minuit, mail ambigu depuis six heures, shell bloqué — trois pauses, trois mécanismes. Missions persistées, blackboard, checkpoints et étapes humaines sur Atlas v2, en miroir de la durabilité Compass v1."
tags: agents, atlas, checkpoints, human-in-the-loop, orchestration, production, temporal
series: atlas-orchestration
series_part: 2
---


# Workflows agents en production : checkpoints, étapes humaines et reprise après échec

*L'article 1 posait où le LLM intervient. Celui-ci répond à : que se passe-t-il quand le process plante, ou quand un humain doit approuver ?*

---

Dans [l'article précédent](prompt_chaining.md), on a vu comment un DAG YAML cadre les steps `tool`, `agent` et `human` — et comment le routing entre eux ne consomme pas de tokens.

Mais un workflow en prod ne se termine pas quand le YAML est valide. Il se termine quand :

- le serveur a redémarré à minuit pendant la step `review` ;
- un mail ambigu attend une décision humaine depuis six heures ;
- un agent a tenté `rm -rf` et la policy a bloqué l'outil shell.

Trois situations différentes. Trois mécanismes différents. Les confondre est le piège classique des runtimes agent « stateless ».

Sur **Compass v1**, Temporal portait la durabilité : crash, pause multi-jours, idempotence webhook. Sur **Atlas v2**, missions persistées, checkpoints et étapes humaines couvrent le même besoin — sans ops Temporal. Cet article décrit comment.

![Schéma : trois pauses en production — step human, checkpoint, approval policy — missions et blackboard Atlas v2](/images/checkpoints_human_steps_fr.png)

*Vue d'ensemble — les mécanismes développés dans cet article.*

---

## Trois pauses, trois mécanismes

Avant d'entrer dans le code, une distinction utile :

| Situation | Mécanisme Atlas | Statut typique | Reprise |
|-----------|-----------------|----------------|---------|
| **Étape humaine déclarée** | Step `type: human` dans le YAML | `waiting_human` | `atlas mission approve` |
| **Crash / kill -9** | Checkpoint + mission persistée | `failed` ou état incohérent | `atlas mission resume` |
| **Tool risqué (shell, etc.)** | `PolicyGate` → `require_approval` | Session en attente d'approval | `atlas approve resolve` |

```mermaid
flowchart TB
    subgraph Pause_metier["Pause métier — graphe entier"]
        H[type: human + when:]
        H --> WH[waiting_human]
        WH --> MA[mission approve]
    end
    subgraph Pause_crash["Crash accidentel — état technique"]
        CP[CreateCheckpoint]
        CP --> SNAP[snapshot mission + blackboard]
        SNAP --> MR[mission resume]
    end
    subgraph Pause_securite["Gate sécurité — un tool call"]
        PG[PolicyGate]
        PG --> RA[require_approval]
        RA --> AR[approve resolve]
    end
    style H fill:#c90,color:#fff
    style CP fill:#4a9,color:#fff
    style PG fill:#c33,color:#fff
```

Ce n'est pas la même chose :

- La **step human** est une pause *métier* planifiée dans le graphe (« choisir l'action pour ce mail »).
- Le **checkpoint** est une photo *technique* de l'état (steps + blackboard + curseur runtime).
- L'**approval policy** est une gate *sécurité* sur un tool call individuel, pas sur le workflow entier.

Les trois peuvent coexister dans un même run. L'article 1 a couvert hooks et policy en transit ; ici on zoome sur mission, blackboard, human steps et checkpoints.

---

## La mission : unité de travail persistée

Un chat REPL est une session. Une **mission** est une exécution workflow (ou legacy BMAD) **persistée en base** : SQLite par profil (`~/.atlas/profiles/`) ou PostgreSQL en prod.

```mermaid
flowchart TB
    subgraph Mission["Mission persistée"]
        M[missions]
        SR[step_runs]
        BB[blackboard_entries]
        CP_TBL[mission_checkpoints]
    end
    WF[Workflow YAML] -->|StartWorkflowRun| M
    M --> SR
    M --> BB
    M --> CP_TBL
    SR -->|status par step| EXEC[WorkflowExecutor]
    BB -->|sections typées| EXEC
```

Chaque mission porte :

- un `workflow_id` (ex. `gmail_triage`, `code_issue`) ;
- des **step_runs** — un enregistrement par step du DAG, avec statut et tentatives ;
- un **blackboard** — état partagé typé entre les steps.

États possibles d'un step run :

```mermaid
stateDiagram-v2
    [*] --> pending
    pending --> running
    running --> done
    running --> failed
    running --> skipped
    running --> waiting_human
    waiting_human --> running: mission approve
    failed --> running: retry / resume
```

Le moteur valide le DAG (pas de cycles, transitions légales). Le LLM propose du contenu ; **le moteur** décide si un step peut s'exécuter.

Lancer un workflow crée implicitement une mission :

```bash
ATLAS_INPUT_MAILBOX_PATH="$(pwd)/examples/fixtures/mailbox" \
./bin/atlas workflow run examples/workflows/gmail_triage.yml
```

Inspection :

```bash
./bin/atlas mission status MISSION_ID
./bin/atlas mission blackboard MISSION_ID
```

---

## Le blackboard : mémoire structurée entre les steps

Les steps ne passent pas des strings JSON en chaîne. Ils lisent et écrivent sur un **blackboard** — sections typées, versionnées, avec verrouillage optimiste.

| Section | Writer typique | Reader typique |
|---------|----------------|----------------|
| `artifacts` | developer, handlers tool | reviewer, steps suivantes |
| `decisions` | agent, heuristiques | steps `human`, routing `when:` |
| `questions` | developer | architect |
| `risks` | reviewer | all |

Exemple : dans `gmail_triage.yml`, le filter heuristique pose `decisions.needs_user_action` ; la step `human` ne s'exécute que si la condition est vraie.

```yaml
- id: filter
  type: tool
  depends_on: [fetch]
  handler: mail.heuristic_filter
  outputs:
    section: artifacts
    key: filtered_batch

- id: triage
  type: agent
  depends_on: [filter]
  role: inbox_classifier
  inputs: [artifacts.filtered_batch]
  outputs:
    section: decisions
    key: classifications

- id: user_actions
  type: human
  depends_on: [triage]
  when: decisions.needs_user_action
  prompt: "Choose action for each ambiguous mail"
```

```mermaid
flowchart LR
    filter[filter<br/>tool] -->|artifacts.filtered_batch| triage[triage<br/>agent]
    triage -->|decisions.classifications| triage
    triage -->|decisions.needs_user_action| human[user_actions<br/>human]
    triage -->|skip| done[workflow done]
    human -->|payload approve| suite[steps suivantes]
    style filter fill:#666,color:#fff
    style triage fill:#4a9,color:#fff
    style human fill:#c90,color:#fff
```

Le routing `when:` est évalué **sans LLM** — même logique que dans l'article 1. Si aucun mail est ambigu, la step `user_actions` est **skipped** ; le workflow continue sans pause humaine.

Le blackboard survit à la mission. C'est ce qui permet de reprendre sans re-fetcher les mails ni re-classifier tout le batch.

---

## Étapes humaines : pause métier, pas crash

Quand une step `type: human` s'exécute et qu'aucune approbation automatique est configurée, le workflow **s'arrête proprement** :

```text
connect → fetch → filter → triage → user_actions ⏸ waiting_human
```

```mermaid
sequenceDiagram
    participant WF as WorkflowExecutor
    participant DB as Mission / step_runs
    participant Op as Opérateur CLI

    WF->>DB: triage done
    WF->>DB: user_actions → waiting_human
    Note over WF,DB: steps suivantes = pending

    Op->>DB: mission approve --step user_actions --payload JSON
    DB->>WF: resume(human_payload)
    WF->>DB: user_actions → done
    WF->>WF: enchaîne le DAG
```

Reprise via CLI :

```bash
./bin/atlas mission approve MISSION_ID \
  --step user_actions \
  --payload '{"approved": true, "actions": {"msg-42": "archive"}}'
```

Le supervisor recharge la mission, appelle `executor.resume` avec le payload humain, marque la step `done`, et enchaîne le reste du DAG.

### Compass v1 vs Atlas v2 sur l'humain

| | **Compass v1** | **Atlas v2** |
|---|----------------|--------------|
| Pause longue | Conversation pipeline + spawn children + wait | Step `human` + `waiting_human` |
| Surface | Thread GitLab / Jira | CLI, Operator API, gateway Discord (en cours) |
| Déclaration | Catalogue DB, orchestrateur dédié | Ligne YAML `type: human` + `when:` |
| Durabilité pause | Temporal (multi-jours) | Mission persistée + reprise |

```mermaid
flowchart LR
    subgraph Compass_v1["Compass v1 — conversation longue"]
        C1[message @bot] --> C2[intent pipeline]
        C2 --> C3[spawn CatalogPipeline]
        C3 --> C4[wait humain]
        C4 --> C1
    end
    subgraph Atlas_v2["Atlas v2 — step dans le graphe"]
        A1[triage agent] --> A2{when: needs_user_action?}
        A2 -->|oui| A3[human step]
        A2 -->|non| A4[done]
        A3 --> A5[mission approve]
        A5 --> A4
    end
```

En v1, une conversation multi-tours spawnait des pipelines catalogue en arrière-plan et rebouclait après réponse humaine. En v2, le même besoin court se déclare **dans le graphe** — plus simple pour les workflows bornés ; les conversations très longues restent un sujet d'évolution (gateway, swarm).

---

## Checkpoints : reprise après crash

Les étapes humaines gèrent la pause *volontaire*. Les **checkpoints** gèrent la catastrophe *accidentelle*.

Un checkpoint est un snapshot JSON persisté :

```json
{
  "mission_id": "...",
  "mission_status": "running",
  "step_states": { "workdir": { "status": "done", "attempt": 1 } },
  "blackboard_snapshot": { "artifacts": { "branch": { "value": { "name": "feature/oauth" } } } },
  "runtime_cursor": { "session_ids": { "implement": "sess-abc" } },
  "cost_tokens": 12345
}
```

```mermaid
flowchart TB
    RUN[Workflow en cours] --> SNAP[CreateCheckpoint]
    SNAP --> TBL[(mission_checkpoints)]
    CRASH[kill -9 / crash] --> BROKEN[step_runs failed<br/>blackboard perdu]
    TBL --> RESTORE[ResumeFromCheckpoint]
    RESTORE --> MISSION[mission + blackboard restaurés]
    MISSION --> CONTINUE[RunWorkflow continue: true]
    CONTINUE --> RUN
    style CRASH fill:#c33,color:#fff
    style SNAP fill:#4a9,color:#fff
```

Création explicite après un run :

```bash
./bin/atlas workflow run examples/workflows/code_issue.yml --checkpoint --team dev
```

Ou via `CreateCheckpoint` pendant l'exécution supervisor — typiquement après des steps coûteuses, avant un step agent risquée.

### Scénario : crash simulé

Le spec de reprise fait exactement ce qu'on veut en prod :

1. Start `code_issue` — step `workdir` complétée, branche écrite sur le blackboard.
2. `CreateCheckpoint` — snapshot step states + blackboard + curseur session agent.
3. **Simulation crash** — step_runs marqués `failed`, blackboard effacé.
4. `ResumeFromCheckpoint` — restaure mission, step_runs, blackboard.
5. `RunWorkflow` avec `continue: true` — reprend au step `clone`, pas au début.

CLI :

```bash
./bin/atlas mission resume CHECKPOINT_ID --workflow examples/workflows/code_issue.yml
```

La commande restaure l'état, puis relance le supervisor pour continuer le DAG depuis le point cohérent.

### Compass v1 vs Atlas v2 sur la durabilité

| | **Compass v1** | **Atlas v2** |
|---|----------------|--------------|
| Moteur durable | Temporal (`CatalogPipelineWorkflow`) | `atlas-mission` + supervisor |
| Granularité reprise | Activity Temporal (step catalogue) | Step DAG + checkpoint explicite |
| Pause multi-jours | Native Temporal | Mission `waiting_human` + checkpoint |
| Ops | Cluster Temporal, workers | SQLite / Postgres, pas de Temporal |

```mermaid
flowchart TB
    subgraph V1["Compass v1"]
        T[Temporal] --> A1[before steps]
        T --> A2[agent step]
        T --> A3[after steps]
    end
    subgraph V2["Atlas v2"]
        SUP[Supervisor] --> MISS[Mission persistée]
        MISS --> DAG[YAML DAG steps]
        MISS --> CP[Checkpoints optionnels]
    end
```

### Ce que le checkpoint ne remplace pas

Un checkpoint n'est pas une undo magique sur le LLM. Si le step `implement` était *en cours* au milieu d'une boucle tool (trois appels shell, crash sur le troisième), le curseur runtime (`session_ids`) aide à rattacher la session agent — mais le rejeu des tool calls dépend de l'idempotence des handlers et de la policy.

C'est le même compromis que LangGraph (checkpoint au super-step, pas à l'intérieur d'un long node) ou Temporal (activity complète rejouée). Atlas est explicite sur ce grain de reprise.

---

## Policy gate et approvals durables

L'[article 1](prompt_chaining.md) a présenté hooks et `PolicyGate` sur chaque tool call. En prod, une nuance supplémentaire : certaines actions exigent une **approval durable** en base — pas seulement une pause workflow.

```mermaid
flowchart LR
    H1[pre_hook] --> H2[guardrails] --> H3[PolicyGate]
    H3 -->|allow| H4[execute]
    H3 -->|deny| H5[blocked]
    H3 -->|require_approval| H6[(approval_requests DB)]
    H6 --> H7[approve resolve]
    H7 --> H4
    H4 --> H8[post_hook]
    style H3 fill:#c33,color:#fff
```

`config/policy.yml` définit allow / deny / require_approval par capability et surface (`cli`, `gateway`, `workflow`, `mcp`). En prod, `shell:exec` est typiquement `require_approval` — le tool ne part pas tant qu'un humain n'a pas validé, même si le process redémarre.

```bash
./bin/atlas approve list
./bin/atlas approve resolve REQUEST_ID --decision allow
```

**Ne pas confondre** avec `mission approve` :

| Commande | Porte sur | Exemple |
|----------|-----------|---------|
| `mission approve` | Step workflow `human` | « Quelle action pour ce mail ? » |
| `approve resolve` | Tool call individuel | « OK pour cette commande shell » |

Les hooks peuvent **deny** avant la policy ; la policy peut **require_approval** ; la step human peut **pause** le graphe entier. Couches complémentaires, pas redondantes.

---

## Scénario bout en bout : triage mail avec branche humaine

Reprenons `gmail_triage` comme fil conducteur — il combine déterministe, LLM et humain.

```mermaid
flowchart TD
    START[gmail_triage] --> A[Cas A : tout clair]
    START --> B[Cas B : mail ambigu]
    START --> C[Cas C : crash]

    A --> A1[filter sans needs_user_action]
    A1 --> A2[human skipped → done]

    B --> B1[waiting_human]
    B1 --> B2[mission approve]
    B2 --> B3[suite du DAG]

    C --> C1[checkpoint après filter]
    C1 --> C2[crash simulé]
    C2 --> C3[mission resume]
    C3 --> C4[triage sans re-fetch]

    style A fill:#4a9,color:#fff
    style B fill:#c90,color:#fff
    style C fill:#c33,color:#fff
```

```text
[tool: connect]     0 token — ouvre la mailbox
[tool: fetch]       0 token — lit les .eml
[tool: filter]      0 token — heuristique newsletter / invoice / ambiguous
[agent: triage]     LLM — classe le batch déjà filtré
[human: user_actions]  pause SI decisions.needs_user_action
```

**Cas A — tout est clair :** filter ne pose pas `needs_user_action` → step `user_actions` skipped → pas de pause.

**Cas B — mail ambigu :** workflow en `waiting_human` → notification (CLI, Discord, Operator SPA) → opérateur approve avec payload JSON → suite.

**Cas C — crash pendant triage :** checkpoint après `filter` → `mission resume` restaure le batch filtré ; l'agent ne re-classifie pas depuis zéro.

Trois chemins, un seul YAML. C'est la différence avec une prompt chain où tout repose sur la mémoire conversationnelle.

---

## Toujours cleanup, même en échec

L'article 1 mentionnait `always: true` sur le cleanup de `code_issue`. En prod, c'est la paire naturelle des checkpoints :

```yaml
- id: cleanup
  type: tool
  depends_on: [push]
  handler: fs.remove_workdir
  always: true
```

```mermaid
flowchart LR
    push[push] -->|success| cleanup[cleanup always]
    push -->|failed| cleanup
    cleanup --> end[workdir supprimé]
    style cleanup fill:#666,color:#fff
```

Si `push` échoue, `cleanup` s'exécute quand même. Si la mission est reprise depuis un checkpoint, le moteur ne recrée pas un workdir fantôme — l'état persisté dit ce qui a déjà tourné.

Compass v1 faisait pareil via segment `after` + `ExecutionLifecycle` en `ensure`. Atlas v2 porte ça dans le DAG. La leçon v1 → v2 ne change pas : **ne laissez pas l'échec agent sans teardown déterministe**.

---

## Tableau récap : quand utiliser quoi

| Besoin | Mécanisme | Commande / config |
|--------|-----------|-------------------|
| Pause métier planifiée | `type: human`, `when:` | `mission approve --step ... --payload` |
| Survie crash / kill | Checkpoint | `workflow run --checkpoint`, `mission resume` |
| Gate tool shell / MCP | PolicyGate + approval DB | `approve list`, `approve resolve` |
| Gate script custom | Hooks | `config/hooks.yml` |
| État partagé steps | Blackboard | `mission blackboard` |
| Skip sans LLM | `when:` sur step | YAML |

```mermaid
flowchart TD
    START{Besoin prod} --> Q1{Pause métier<br/>dans le graphe ?}
    Q1 -->|oui| HUMAN[type: human + mission approve]
    Q1 -->|non| Q2{Crash / kill -9 ?}
    Q2 -->|oui| CP[checkpoint + mission resume]
    Q2 -->|non| Q3{Tool risqué<br/>shell / MCP ?}
    Q3 -->|oui| POL[PolicyGate + approve resolve]
    Q3 -->|non| Q4{Gate custom ?}
    Q4 -->|oui| HOOK[hooks.yml]
    style HUMAN fill:#c90,color:#fff
    style CP fill:#4a9,color:#fff
    style POL fill:#c33,color:#fff
```

---

## Conclusion

1. **Prod** commence où le prototype s'arrête : état persisté, reprise, humain dans la boucle.
2. **Trois pauses, trois outils** — step human, checkpoint, approval policy. Ne les fusionnez pas.
3. **Compass v1 → Atlas v2** : même exigence de durabilité, stack plus légère — missions + checkpoints plutôt que Temporal pour le scope Agent OS local-first.
4. Le **blackboard** et les **step_runs** rendent le DAG inspectable : `mission status` remplace le « où en est le script Python ? ».

L'article 1 : *où* le LLM intervient. Celui-ci : *comment le système survit* quand le LLM ou l'humain prend du temps.

Prochain article : **mesurer et améliorer** — benchmark harness Atlas vs Hermes, session reflection, staging promotion. Pas seulement « ça marche », mais « ça s'améliore avec preuves ».

---

**Suite de la série :** [Article 1 — DAG YAML vs prompt chaining](prompt_chaining.md)

**Ressources :**

- [Anthropic — Building Effective Agents](https://www.anthropic.com/engineering/building-effective-agents) (human-in-the-loop, programmatic checks)
- [EPIC-03 — Mission, blackboard, checkpoints](https://github.com/RenaudGAGNON/Atlas/blob/main/docs/epics/EPIC-03-agent-os-p0.md)
- [EPIC-27 — Policy gate](https://github.com/RenaudGAGNON/Atlas/blob/main/docs/epics/EPIC-27-policy-gate.md)
