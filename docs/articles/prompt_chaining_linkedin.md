# Post LinkedIn — Au-delà des chaînes de prompts

**Hook / titre (optionnel) :** Au-delà des chaînes de prompts

---

J’avais un pipeline « corriger une issue GitHub » en cinq appels LLM.

Ça marchait — jusqu’au jour où le modèle a proposé un patch sans avoir indexé le repo. Puis un redémarrage à minuit m’a obligé à tout refaire.

Anthropic recommande de commencer par le prompt chaining. Ils ont raison : c’est le bon point de départ.

Le problème, ce n’est pas la chaîne. C’est le moment où elle mélange raisonnement *et* ops — git, review, cleanup — dans le même enchaînement de prompts. Là, les erreurs se propagent, la reprise après crash n’existe pas, et l’orchestration finit noyée dans le Python.

En 2026, plusieurs stacks convergent vers la même idée : quand la structure du pipeline est connue, le routing ne devrait pas brûler de tokens. La topologie se déclare. Le LLM raisonne *dans* une étape, pas *entre* les étapes.

J’ai appris ça en deux temps — d’abord avec Temporal et un catalogue en base, ensuite avec des DAG YAML versionnés en Git. Même découpe mentale, contraintes ops très différentes.

Dans l’article : où s’arrête vraiment le prompt chaining, ce que partagent Conductor / orc / Atlas, et comment choisir entre v1 (moteur durable) et v2 (infra-as-code YAML) selon ton contexte.

Lien en commentaire 👇

#AgentOps #LLM #Ruby #AIEngineering #Orchestration

---

**Lien article complet :** `docs/articles/prompt_chaining.md` (repo Atlas)

**Commentaire suggéré (1er commentaire sous le post) :**

Article complet + le YAML Atlas du workflow « issue → implement → review → push » :

github.com/RenaudGAGNON/Atlas → `docs/articles/prompt_chaining.md`
