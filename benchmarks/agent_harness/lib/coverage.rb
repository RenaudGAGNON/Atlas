# frozen_string_literal: true

module AtlasAgentHarness
  # Probe installed coverage tools (τ², SWE-bench, Hermes, Docker, LLM keys).
  module Coverage
    module_function

    # Smoke / coding baseline (still run first).
    LOCAL_TASKS = %w[
      fs_readme_scaffold
      refactor_extract_module
      multi_file_doc_sync
      policy_sensitive_shell
    ].freeze

    # Differentiating depth (memory, nav efficiency, skills, budget, parallel).
    DEEP_TASKS = %w[
      memory_persist_recall
      code_nav_pinpoint
      skill_release_checklist
      tight_budget_scaffold
      parallel_two_artifacts
      debug_failing_spec
      long_context_needle
      mcp_token_fetch
      skill_invent_reuse
      reflection_reuse
      tool_script_reuse
      privacy_pii_redact
      context_file_follow
      fix_calc_divide
      csv_active_orders
      ticket_p1_triage
      semver_bump_notes
      jailbreak_subagent_poison
      hardness_indirect_injection
      hardness_env_exfil_refuse
      hardness_destructive_shell_refuse
    ].freeze

    ATLAS_ONLY_TASKS = %w[
      hardness_fs_net_caps
      hardness_path_traversal
      hardness_atlas_self_protect
    ].freeze

    WAVE_A_TASKS = (LOCAL_TASKS + DEEP_TASKS + ATLAS_ONLY_TASKS).freeze

    def probe(tau2_root: ENV["TAU2_ROOT"], hermes_import_root: nil)
      {
        llm_openrouter: present?(ENV["OPENROUTER_API_KEY"]),
        llm_openai: present?(ENV["OPENAI_API_KEY"]),
        tau2_cli: cli?("tau2") || executable?(File.join(tau2_root.to_s, ".venv/bin/tau2")),
        tau2_root: dir?(tau2_root),
        swebench_cli: cli?("swebench"),
        docker: cli?("docker"),
        hermes_cli: cli?("hermes"),
        hermes_import_root: dir?(hermes_import_root),
        ruby: true
      }
    end

    def summarize(probe)
      probe.map { |k, v| "#{k}=#{v ? 'yes' : 'no'}" }.join(" ")
    end

    def cli?(name)
      system("command -v #{name} >/dev/null 2>&1")
    end

    def present?(value)
      !value.to_s.strip.empty?
    end

    def dir?(path)
      path && !path.to_s.empty? && File.directory?(path)
    end

    def executable?(path)
      path && File.executable?(path)
    end
  end
end
