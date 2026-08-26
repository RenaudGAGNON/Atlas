# frozen_string_literal: true

module Atlas
  module Supervisor
    # Orchestrates stage → validate → propose for tools/plugins.
    class StagingPromotionService
      include Atlas::Types::ResultMixin

      def initialize(config_root: Dir.pwd, db: nil, improvement_bridge: nil)
        @config_root = config_root
        @db = db
        @staging = ToolStagingStore.new(config_root: config_root)
        @validator = PromotionValidator.new(config_root: config_root, improvement_bridge: improvement_bridge)
      end

      def ingest_write!(path:, content: nil)
        return failure(Atlas::Types::ValidationError.new("not a staging path")) unless staging_target?(path)

        item = if plugin_path?(path)
                 @staging.stage_plugin!(source_dir: File.dirname(expand(path)), name: plugin_name(path))
               else
                 @staging.stage_tool!(source_path: path, content: content)
               end

        proposal = create_proposal!(item)
        @staging.update!(item.id, proposal_id: proposal[:id])

        if ENV["ATLAS_AUTO_VALIDATE_STAGING"] == "1"
          validate_and_attach!(item.id)
        else
          success(item: item, proposal: proposal, auto_validated: false)
        end
      end

      def validate_staging!(staging_id)
        item = @staging.find(staging_id)
        return failure(Atlas::Types::ValidationError.new("staging item not found")) unless item

        validate_and_attach!(staging_id)
      end

      private

      def validate_and_attach!(staging_id)
        item = @staging.find(staging_id)
        result = @validator.call(item: item)
        return result if result.failure?

        report = result.value!
        status = report["accepted"] ? "validated" : "rejected"
        @staging.update!(staging_id, status: status, validation: report)

        if item.proposal_id && @db
          store = ImprovementProposalStore.new(@db)
          store.update_payload!(item.proposal_id, validation: report, staging_validation: report)
          store.update_status!(item.proposal_id, "rejected") unless report["accepted"]
        end

        success(item: @staging.find(staging_id), validation: report)
      end

      def create_proposal!(item)
        raise Atlas::Types::ValidationError, "db required for proposals" unless @db

        kind = item.kind == "plugin" ? "plugin.enable" : "tool.promote"
        store = ImprovementProposalStore.new(@db)
        store.create!(
          session_id: "staging-#{item.id}",
          kind: kind,
          rationale: "Staged #{item.kind} `#{item.name}` from #{item.source_path} — requires validation before promotion",
          payload: {
            staging_id: item.id,
            name: item.name,
            source_path: item.source_path,
            staging_path: item.staging_path,
            kind: item.kind
          }
        )
      end

      def staging_target?(path)
        norm = path.to_s.tr("\\", "/")
        norm.match?(%r{\A(\.?/?)?tools/}) ||
          norm.match?(%r{\A\.atlas/staging/}) ||
          norm.match?(%r{\A(\.?/?)?\.atlas/plugins/})
      end

      def plugin_path?(path)
        path.to_s.include?("plugin.yaml") || path.to_s.match?(%r{\.atlas/(staging/)?plugins/})
      end

      def plugin_name(path)
        parts = path.to_s.split("/")
        idx = parts.index("plugins")
        return File.basename(path, ".yaml") unless idx

        parts[idx + 1] || File.basename(File.dirname(path))
      end

      def expand(path)
        File.expand_path(path.to_s, @config_root)
      end
    end
  end
end
