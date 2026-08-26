# frozen_string_literal: true

require "time"

require_relative "settings_store"

module AtlasAgentHarness
  module Tui
    # Serializable benchmark run configuration from the TUI.
    RunConfig = Data.define(
      :mode,
      :model,
      :run_id,
      :seeds,
      :judge,
      :compare,
      :run_atlas,
      :run_hermes,
      :waves,
      :suite,
      :fixture,
      :tau2_exec,
      :tau2_domain,
      :tau2_num_tasks,
      :swebench_eval,
      :swebench_dataset,
      :enabled_task_ids,
      :tau2_root
    ) do
      MODES = %w[local_atlas local_hermes local_both protocol unified].freeze
      SUITES = %w[local tau2 swebench all].freeze
      WAVES = %w[A B C check].freeze

      def self.defaults
        settings = SettingsStore.load
        new(
          mode: "local_atlas",
          model: ENV.fetch("ATLAS_BENCH_MODEL", "openai/gpt-4o"),
          run_id: Time.now.utc.strftime("%Y%m%dT%H%M%SZ"),
          seeds: 1,
          judge: true,
          compare: false,
          run_atlas: true,
          run_hermes: true,
          waves: %w[A B C],
          suite: "local",
          fixture: false,
          tau2_exec: false,
          tau2_domain: "mock",
          tau2_num_tasks: 5,
          swebench_eval: false,
          swebench_dataset: "lite",
          enabled_task_ids: [],
          tau2_root: settings[:tau2_root]
        )
      end

      def cycle_mode!
        idx = MODES.index(mode) || 0
        with(mode: MODES[(idx + 1) % MODES.length])
      end

      def cycle_suite!
        idx = SUITES.index(suite) || 0
        with(suite: SUITES[(idx + 1) % SUITES.length])
      end

      def seed_run_id(index)
        seeds <= 1 ? run_id : "#{run_id}-s#{index}"
      end

      def llm_ready?
        !ENV.fetch("OPENROUTER_API_KEY", "").strip.empty? ||
          !ENV.fetch("OPENAI_API_KEY", "").strip.empty?
      end
    end
  end
end
