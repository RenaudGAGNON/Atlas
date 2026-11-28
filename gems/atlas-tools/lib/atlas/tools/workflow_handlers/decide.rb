# frozen_string_literal: true

module Atlas
  module Tools
    module WorkflowHandlers
      module Decide
        module_function

        def register(registry)
          registry.register("decide.batch") { |ctx| batch(ctx) }
          registry
        end

        def batch(ctx)
          require "atlas/router"

          inputs = ctx.workflow_run.inputs || {}
          step_inputs = ctx.respond_to?(:step_inputs) ? (ctx.step_inputs || {}) : {}
          params = inputs.merge(step_inputs).transform_keys(&:to_s)

          items = params["items"] || blackboard_items(ctx, params["items_from"])
          questions = params["questions"] || params["decide_questions"]
          text_key = params["text_key"] || "text"
          filter = params["filter"] || params["keep_if"] && { "keep_if" => params["keep_if"] }

          batch = Atlas::Router::DecisionFactory.build_batch(config_root: Dir.pwd)
          raise Atlas::Tools::Error, "decision stack disabled (config/decision.yml)" if batch.nil?

          result = batch.call(
            items: Array(items),
            questions: questions,
            text_key: text_key,
            filter: filter
          )
          raise result.failure if result.failure?

          payload = result.value!
          ctx.workflow_run.write_blackboard(section: "decide", key: "batch", value: payload)
          ctx.workflow_run.write_blackboard(section: "decide", key: "kept", value: payload["kept"])
          ctx.workflow_run.write_blackboard(section: "artifacts", key: "kept", value: payload["kept"])
          payload
        end

        def blackboard_items(ctx, path)
          return [] if path.to_s.empty?

          section, key = path.to_s.split(".", 2)
          ctx.workflow_run.blackboard.dig(section, key) ||
            ctx.workflow_run.blackboard.dig(section.to_s, key.to_s)
        end
      end
    end
  end
end
