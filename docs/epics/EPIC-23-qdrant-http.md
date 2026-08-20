# EPIC-23 — Client Qdrant HTTP + recall hybride

**Statut** : Done P3-slice — 2026-08-18

| Attribut | Valeur |
|----------|--------|
| **Phase** | P3 |
| **Dépend de** | [EPIC-02](EPIC-02-memory-p0.md), [EPIC-22](EPIC-22-early-stop-compress.md) |
| **Gems** | `atlas-memory` |

## Objectif

Remplacer le Hash in-process de `QdrantMemoryAdapter` par un vrai client REST (upsert / search), avec dégradation FTS et fusion hybride RRF.

## Livré

- `QdrantHttpClient` : ping `GET /`, `PUT /collections/{name}` (`vectors.size` = `embedder.dimensions`, Cosine), `PUT .../points`, `POST .../points/search`.
- Adapter : plus de `@vectors`. HTTP down ou erreur mid-flight → log + FTS.
- Recall **hybride RRF** (k=60) : fusion FTS + vecteur, dédoublonnage par id.
- `HashEmbedding#dimensions` (8) / `OpenaiEmbedding#dimensions` (1536). Collection suffixée `_d{dim}`.
- Specs CI : mock WEBrick. **Aucun Qdrant live en CI.** Spec live `skip` sauf `QDRANT_URL` + `ATLAS_LIVE_QDRANT=1`.

## User stories

| ID | Story | Critères d'acceptation |
|----|-------|------------------------|
| 23.1 | Client mock | upsert/search contre WEBrick |
| 23.2 | Adapter HTTP | retain/recall passent par REST, pas un Hash |
| 23.3 | Degrade mid-flight | search 500 → FTS |
| 23.4 | RRF | id présent dans les deux listes promu |
| 23.5 | Dimensions | collection `*_d8` avec HashEmbedding |
| 23.6 | Live skip | pending sauf opt-in |

## Hors scope

Service Hindsight self-hosted, client Qdrant gRPC, indexeurs polyglottes.
