# EPIC-18 — Atropos export pipeline (P2-slice, export only)

**Statut** : Done P2-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P2 |
| **Durée estimée** | 3 jours |
| **Dépend de** | [EPIC-09](EPIC-09-quality.md), [EPIC-16](EPIC-16-adapters-export.md) |
| **Gems** | `atlas-eval`, `atlas-cli` |

## Objectif

Transformer les trajectoires mission JSONL (EPIC-16) en format **Atropos-compatible** pour analyse offline ou ingestion future — **sans** boucle d'entraînement RL, **sans** GPU, **sans** tokenisation.

## Schéma export (`atropos.messages.v1`)

Une ligne JSONL par trajectoire mission :

```json
{
  "schema": "atropos.messages.v1",
  "trajectory_id": "mission-uuid",
  "messages": [
    { "role": "assistant", "content": "...", "step_id": "dev" }
  ],
  "tool_calls": [
    { "name": "git.commit", "result": { "ok": true } }
  ],
  "reward": 0.82,
  "scores": {
    "weighted_total": 0.82,
    "completeness": 1.0
  },
  "metadata": {
    "exported_at": "2026-08-18T12:00:00Z",
    "export_only": true
  }
}
```

Ce schéma est adjacent au format messages+reward utilisé par les pipelines Hermes/Atropos pour l'export offline. Il **ne** contient **pas** les champs tokenisés (`tokens`, `masks`, `ref_logprobs`) requis pour l'entraînement GRPO live.

## Périmètre livré

- `Atlas::Eval::ExportAtroposDataset` — lit le JSONL trajectoire, agrège messages/tool_calls, extrait `reward` depuis `weighted_total`.
- Filtre optionnel `--min-score` : exclut les trajectoires sous le seuil (pas de fichier écrit).
- CLI : `atlas export atropos --mission ID --output PATH [--min-score 0.5]`.
- Spec : fixture trajectoire → JSONL Atropos attendu.

## Export only — pas de GPU

Atlas produit des fichiers JSONL statiques. Aucune dépendance Atropos, aucun serveur de trajectoires, aucun entraînement RL. Pour un pipeline d'entraînement complet, exporter puis ingérer manuellement dans Atropos/Hermes.

## Hors scope

- Entraînement Atropos / GRPO / DPO
- Tokenisation modèle
- Serveur trajectory API live
- GPU / CUDA

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 18.1 | Transform JSONL | Trajectoire EPIC-16 → schéma `atropos.messages.v1` |
| 18.2 | CLI export | `atlas export atropos -m ID -o out.jsonl` écrit le fichier |
| 18.3 | Filtre score | `--min-score 0.5` exclut trajectoires faibles |
| 18.4 | Doc export-only | README + epic documentent l'absence de training loop |

## Definition of Done (P2-slice)

- [x] `ExportAtroposDataset` + spec fixture
- [x] CLI `export atropos`
- [x] Filtre `--min-score`
- [x] Documentation export-only
- [ ] Pipeline entraînement GPU Atropos

## Démo

```bash
# Après une mission complétée
RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas export trajectories --mission MISSION_ID

RUBY_YJIT_ENABLE=1 bundle exec ruby exe/atlas export atropos \
  --mission MISSION_ID \
  --output /tmp/mission-atropos.jsonl \
  --min-score 0.5
```

## Références

- [EPIC-16 Trajectory export](EPIC-16-adapters-export.md)
- [EPIC-09 Eval](EPIC-09-quality.md)
- [NousResearch/atropos](https://github.com/NousResearch/atropos) — API ScoredData (hors scope entraînement)
