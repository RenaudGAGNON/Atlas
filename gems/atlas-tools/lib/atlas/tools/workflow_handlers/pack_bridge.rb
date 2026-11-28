# frozen_string_literal: true

module Atlas
  module Tools
    module WorkflowHandlers
      # Bridge pack tools (Atlas.tool) into workflow handler registry so YAML
      # workflows can chain single-purpose tools without duplicating logic.
      module PackBridge
        module_function

        def register(registry)
          loader = Atlas::Tools::ToolPackLoader.new
          tool_registry = Atlas::Tools::Boot.default_registry(load_tool_packs: true)
          loader.tool_names.each do |name|
            next if registry.registered?(name)

            registry.register(name) do |ctx|
              dispatch_pack_tool(tool_registry, name, ctx)
            end
          end
        end

        def dispatch_pack_tool(tool_registry, name, ctx)
          args = stringify_keys(ctx.inputs || {})
          args = args.merge(stringify_keys(ctx.workflow_run.inputs)) if args["text"].to_s.empty?
          if args["text"].to_s.empty?
            board = ctx.workflow_run.blackboard
            args["text"] = board.dig("text", "value") || board.dig("artifacts", "text") || ""
          end

          response = tool_registry.dispatch(name, arguments: args)
          text = response.respond_to?(:text_content) ? response.text_content.to_s : response.to_s
          details = response.respond_to?(:details) ? response.details : {}
          ctx.workflow_run.write_blackboard(section: "text", key: "value", value: text) if text && !text.empty?
          { tool: name, text: text, details: details }
        end

        def stringify_keys(hash)
          hash.to_h.transform_keys(&:to_s)
        end
      end
    end
  end
end
