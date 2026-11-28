# frozen_string_literal: true

require "fileutils"
require "yaml"

module Atlas
  module Supervisor
    class ApplyProposal
      include Atlas::Types::ResultMixin

      ALLOWED = %w[
        router.downshift
        packing.tighten_volatile
        org.reduce_subagent_depth
        workflow.raise_early_stop
        memory.promote_failure
        tool.promote
        plugin.enable
        skill.promote
      ].freeze

      def initialize(store:, config_root: Dir.pwd, failure_pipeline: nil, staging_store: nil)
        @store = store
        @config_root = config_root
        @failure_pipeline = failure_pipeline
        @staging_store = staging_store || ToolStagingStore.new(config_root: config_root)
      end

      def call(proposal_id:)
        proposal = @store.find(proposal_id)
        return failure(Atlas::Types::ValidationError.new("proposal not found")) unless proposal
        return failure(Atlas::Types::ValidationError.new("already #{proposal[:status]}")) unless proposal[:status] == "proposed"
        if proposal[:kind].to_s.start_with?("info.") || proposal.dig(:payload, :informational)
          return failure(Atlas::Types::ValidationError.new("informational only"))
        end
        return failure(Atlas::Types::ValidationError.new("unsupported kind")) unless ALLOWED.include?(proposal[:kind])

        if ENV["ATLAS_IMPROVE_SHADOW"] == "1"
          return success(proposal.merge(status: "shadow", applied: false))
        end

        apply_kind!(proposal)
        updated = @store.update_status!(proposal_id, "applied")
        success(updated.merge(applied: true))
      rescue StandardError => e
        failure(e)
      end

      def reject(proposal_id:)
        proposal = @store.find(proposal_id)
        return failure(Atlas::Types::ValidationError.new("proposal not found")) unless proposal

        success(@store.update_status!(proposal_id, "rejected"))
      end

      private

      def apply_kind!(proposal)
        case proposal[:kind]
        when "router.downshift" then patch_router_default(proposal[:payload])
        when "packing.tighten_volatile" then write_packing_override(proposal[:payload])
        when "org.reduce_subagent_depth" then patch_org_depth(proposal[:payload])
        when "workflow.raise_early_stop" then patch_team_early_stop(proposal[:payload])
        when "memory.promote_failure" then promote_failure(proposal[:payload])
        when "tool.promote" then promote_tool(proposal[:payload])
        when "plugin.enable" then promote_plugin(proposal[:payload])
        when "skill.promote" then promote_skill(proposal[:payload])
        else
          raise Atlas::Types::ValidationError, "unsupported kind"
        end
      end

      def patch_router_default(payload)
        path = File.join(@config_root, "config/router.yml")
        data = YAML.safe_load_file(path) || {}
        data["router"] ||= {}
        data["router"]["default_model"] = payload[:default_model] || payload["default_model"] || "openai/gpt-4o-mini"
        File.write(path, YAML.dump(data))
      end

      def write_packing_override(payload)
        dir = File.join(@config_root, ".atlas/overrides")
        FileUtils.mkdir_p(dir)
        path = File.join(dir, "packing.yml")
        slots = payload[:slots] || payload["slots"] || {}
        File.write(path, YAML.dump({ "slots" => deep_stringify(slots) }))
      end

      def patch_org_depth(payload)
        path = File.join(@config_root, "config/org.yml")
        data = YAML.safe_load_file(path) || {}
        data["org"] ||= {}
        data["org"]["max_subagent_depth"] = (payload[:max_subagent_depth] || payload["max_subagent_depth"] || 1).to_i
        File.write(path, YAML.dump(data))
      end

      def patch_team_early_stop(payload)
        path = File.join(@config_root, "config/teams/improvement.yml")
        return unless File.file?(path)

        data = YAML.safe_load_file(path) || {}
        data["team"] ||= {}
        data["team"]["early_stop"] ||= {}
        data["team"]["early_stop"]["min_score"] =
          (payload[:early_stop_min_score] || payload["early_stop_min_score"] || 0.55).to_f
        File.write(path, YAML.dump(data))
      end

      def promote_failure(payload)
        return unless @failure_pipeline

        failure = payload[:failure] || payload["failure"]
        return unless failure.is_a?(Hash)

        id = failure[:id] || failure["id"]
        rule = failure[:preventive_rule] || failure["preventive_rule"] || failure[:root_cause] || failure["root_cause"]
        return unless id && rule

        @failure_pipeline.promote_to_procedural(failure_id: id, preventive_rule: rule.to_s)
      end

      def promote_tool(payload)
        staging_id = payload[:staging_id] || payload["staging_id"]
        item = @staging_store.find(staging_id)
        raise Atlas::Types::ValidationError, "staging item not found" unless item

        validation = payload[:validation] || payload[:staging_validation] || payload["validation"]
        unless validation.is_a?(Hash) && (validation[:accepted] == true || validation["accepted"] == true)
          raise Atlas::Types::ValidationError, "tool.promote requires accepted validation"
        end

        @staging_store.promote!(item)
      end

      def promote_plugin(payload)
        staging_id = payload[:staging_id] || payload["staging_id"]
        item = @staging_store.find(staging_id)
        raise Atlas::Types::ValidationError, "staging item not found" unless item

        validation = payload[:validation] || payload[:staging_validation] || payload["validation"]
        unless validation.is_a?(Hash) && (validation[:accepted] == true || validation["accepted"] == true)
          raise Atlas::Types::ValidationError, "plugin.enable requires accepted validation"
        end

        @staging_store.promote!(item)
      end

      def promote_skill(payload)
        staging_id = payload[:staging_id] || payload["staging_id"]
        item = @staging_store.find(staging_id)
        raise Atlas::Types::ValidationError, "staging item not found" unless item

        validation = payload[:validation] || payload[:staging_validation] || payload["validation"]
        unless validation.is_a?(Hash) && (validation[:accepted] == true || validation["accepted"] == true)
          raise Atlas::Types::ValidationError, "skill.promote requires accepted validation"
        end

        @staging_store.promote!(item)
      end

      def deep_stringify(value)
        case value
        when Hash then value.to_h { |k, v| [k.to_s, deep_stringify(v)] }
        when Array then value.map { |v| deep_stringify(v) }
        else value
        end
      end
    end
  end
end
