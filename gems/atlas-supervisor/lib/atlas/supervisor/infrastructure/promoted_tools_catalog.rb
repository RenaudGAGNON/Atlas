# frozen_string_literal: true

require "yaml"

module Atlas
  module Supervisor
    # Summarizes promoted (approved) tools/plugins for agent context injection.
    class PromotedToolsCatalog
      def initialize(config_root: Dir.pwd, staging_store: nil)
        @config_root = config_root
        @staging_store = staging_store || ToolStagingStore.new(config_root: config_root)
      end

      def summary(role: nil)
        lines = []
        reg = @staging_store.promoted_registry
        Array(reg["tools"]).each do |tool|
          lines << "- tool `#{tool['name']}` → `#{tool['path']}` (promoted #{tool['promoted_at']})"
        end
        Array(reg["plugins"]).each do |plugin|
          lines << "- plugin `#{plugin['name']}` → `#{plugin['path']}` (promoted #{plugin['promoted_at']})"
        end

        if ENV["ATLAS_STAGING_TOOLS"] == "1"
          pending = @staging_store.list(status: "pending")
          pending.each do |item|
            lines << "- [PENDING #{item.kind}] `#{item.name}` — NOT approved, run validate-staging"
          end
        end

        return "" if lines.empty?

        header = "## Promoted tools & plugins\nUse only listed artifacts; pending items require validation.\n"
        header + lines.join("\n")
      end
    end
  end
end
