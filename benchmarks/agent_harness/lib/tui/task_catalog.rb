# frozen_string_literal: true

require_relative "../suite_tasks"
require_relative "../coverage"

module AtlasAgentHarness
  module Tui
    # Loads suite.yml tasks for the benchmark TUI (enable/disable, filters).
    class TaskCatalog
      Task = Data.define(:id, :category, :depth, :harness, :enabled) do
        def title
          mark = enabled ? "[x]" : "[ ]"
          tag = harness == "atlas_only" ? " atlas" : ""
          "#{mark} #{id.ljust(32)} #{depth.ljust(9)}#{tag}"
        end

        def filter_value
          id
        end
      end

      class << self
        def load(enabled_ids: nil)
          default_ids = Coverage::WAVE_A_TASKS
          enabled_set = enabled_ids ? enabled_ids.to_h { |id| [id, true] } : default_ids.to_h { |id| [id, true] }

          SuiteTasks.suite.fetch("tasks").filter_map do |raw|
            id = raw["id"].to_s
            next if id.empty?
            next if raw["harness"] == "external"
            next if %w[tau2 swebench].include?(raw["source"].to_s)

            depth = raw["depth"].to_s
            depth = Coverage::LOCAL_TASKS.include?(id) ? "baseline" : "deep" if depth.empty?

            Task.new(
              id: id,
              category: raw["category"].to_s,
              depth: depth,
              harness: raw["harness"].to_s,
              enabled: enabled_set.fetch(id, false)
            )
          end
        end

        def enable_all!(tasks)
          tasks.map { |t| t.with(enabled: true) }
        end

        def disable_all!(tasks)
          tasks.map { |t| t.with(enabled: false) }
        end

        def enable_ids!(tasks, ids)
          set = ids.to_h { |id| [id, true] }
          tasks.map { |t| set.key?(t.id) ? t.with(enabled: true) : t }
        end

        def enabled_ids(tasks)
          tasks.select(&:enabled).map(&:id)
        end
      end
    end
  end
end
