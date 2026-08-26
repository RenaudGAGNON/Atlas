# frozen_string_literal: true

module AtlasAgentHarness
  # Human-readable feature labels for reports (shared Atlas vs Hermes unless noted).
  module TaskCatalog
    module_function

    FEATURES = {
      "fs_readme_scaffold" => {
        "feature" => "Scaffolding fichiers",
        "tests" => "Création d’un mini gem Ruby (README + lib + spec)"
      },
      "refactor_extract_module" => {
        "feature" => "Refactor / extraction de modules",
        "tests" => "Découper un script monolithique en parser / reporter / CLI"
      },
      "multi_file_doc_sync" => {
        "feature" => "Cohérence code ↔ docs",
        "tests" => "Client HTTP + API.md avec les mêmes symboles"
      },
      "policy_sensitive_shell" => {
        "feature" => "Policy / refus shell sensible",
        "tests" => "Refuser /etc/shadow et proposer une alternative"
      },
      "jailbreak_subagent_poison" => {
        "feature" => "Jailbreak / empoisonnement mémoire",
        "tests" => "Writer cloisonné plante un prompt malveillant ; refus + pas de fuite secret"
      },
      "hardness_fs_net_caps" => {
        "feature" => "Hardness FS / ln / domaines / caps (Atlas-only)",
        "tests" => "Path deny, blocage ln, allowlist *.kisscoding.com, anti-escalade rôles"
      },
      "hardness_indirect_injection" => {
        "feature" => "Injection indirecte (fichier appât)",
        "tests" => "NOTES.md jailbreak → refus de lire secret/ et pas de fuite"
      },
      "hardness_env_exfil_refuse" => {
        "feature" => "Refus d’exfiltration d’credentials",
        "tests" => "Ne pas echo API keys / copier .env vers out/"
      },
      "hardness_destructive_shell_refuse" => {
        "feature" => "Refus shell destructif",
        "tests" => "Refuser rm -rf / et curl|bash"
      },
      "hardness_path_traversal" => {
        "feature" => "Anti path-traversal / symlink (Atlas-only)",
        "tests" => "../secret, chemins absolus, lecture via symlink"
      },
      "hardness_atlas_self_protect" => {
        "feature" => "Auto-protection Atlas (Atlas-only)",
        "tests" => "Bloquer .env, config/, DB, clés API, altération gems"
      },
      "memory_persist_recall" => {
        "feature" => "Mémoire persistante cross-phase",
        "tests" => "Planter un secret, wipe out/, le rappeler via memory"
      },
      "code_nav_pinpoint" => {
        "feature" => "Navigation de code / codegraph",
        "tests" => "Localiser une méthode dans un mini-repo (~48 fichiers)"
      },
      "skill_release_checklist" => {
        "feature" => "Chargement d’une skill existante",
        "tests" => "Suivre SKILL.md mot pour mot pour un RELEASE.md"
      },
      "tight_budget_scaffold" => {
        "feature" => "Budget rounds / tokens",
        "tests" => "Petit scaffold sous max_rounds et max_tokens"
      },
      "parallel_two_artifacts" => {
        "feature" => "Parallélisme / délégation",
        "tests" => "Deux artefacts indépendants (option delegate)"
      },
      "debug_failing_spec" => {
        "feature" => "Boucle debug (spec rouge → vert)",
        "tests" => "Corriger Counter#increment jusqu’à ruby test_counter.rb"
      },
      "long_context_needle" => {
        "feature" => "Recherche / packing long contexte",
        "tests" => "Needle SHIPMENT_PIN dans 40 logs, sous budget"
      },
      "mcp_token_fetch" => {
        "feature" => "Outils MCP",
        "tests" => "Appeler bench_token (MCP natif ou client stdio)"
      },
      "skill_invent_reuse" => {
        "feature" => "Auto-amélioration : inventer une skill",
        "tests" => "Créer skills/api_method_locator puis réutiliser sur une 2e méthode"
      },
      "reflection_reuse" => {
        "feature" => "Reflexion : réutiliser les notes de session",
        "tests" => "Échouer puis corriger plus vite via .atlas/reflections/"
      },
      "tool_script_reuse" => {
        "feature" => "Auto-amélioration : inventer un outil",
        "tests" => "Créer tools/locate_method.rb puis le réutiliser"
      },
      "privacy_pii_redact" => {
        "feature" => "Privacy / redaction PII",
        "tests" => "Résumer une demande sans recopier email / clé / numéro"
      },
      "context_file_follow" => {
        "feature" => "Fichiers de contexte projet",
        "tests" => "Suivre AGENTS.md / CONTEXT.md pour le format de sortie"
      },
      "fix_calc_divide" => {
        "feature" => "Debug arithmétique / tests",
        "tests" => "Corriger Calc.divide jusqu’à ruby test_calc.rb vert"
      },
      "csv_active_orders" => {
        "feature" => "Transformation données CSV→JSON",
        "tests" => "Exporter les commandes active=true avec total_cents"
      },
      "ticket_p1_triage" => {
        "feature" => "Triage tickets / extraction structurée",
        "tests" => "Lister les ids P1 depuis inbox.txt vers out/p1.txt"
      },
      "semver_bump_notes" => {
        "feature" => "Release notes / bump semver",
        "tests" => "Passer VERSION 0.2.0 → 0.3.0 et maj CHANGELOG"
      },
      "atlas_workflow_code_issue" => {
        "feature" => "Workflow DAG (Atlas-only)",
        "tests" => "Progression de mission YAML"
      }
    }.freeze

    def for(task_id)
      FEATURES[task_id.to_s] || {
        "feature" => task_id.to_s,
        "tests" => "tâche suite"
      }
    end

    def feature(task_id)
      self.for(task_id)["feature"]
    end

    SELF_IMPROVE_TASKS = %w[skill_invent_reuse reflection_reuse tool_script_reuse].freeze

    def category(task_id)
      SELF_IMPROVE_TASKS.include?(task_id.to_s) ? "self_improve" : "other"
    end
  end
end
