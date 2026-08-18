# frozen_string_literal: true

require "json"

module Atlas
  module Tools
    module Core
      module_function

      def memory
        Definition.build(:memory) do
          description "Store or recall memory via the memory port"
          capability "memory:write", "memory:read"

          params do
            required(:action).filled(:string)
            optional(:content).maybe(:string)
            optional(:query).maybe(:string)
            optional(:scope).maybe(:string)
          end

          execute do |action:, ctx:, content: nil, query: nil, scope: "default"|
            case action
            when "retain", "write"
              result = ctx.memory_store.retain(
                content: content.to_s,
                scope: scope,
                cognitive_type: :fact,
                metadata: {}
              )
              Atlas::Response.text("Memory retained", details: result)
            when "recall", "read"
              hits = ctx.memory_store.recall(query: query.to_s, scope: scope, limit: 10)
              Atlas::Response.text(JSON.generate(hits), details: { count: hits.size })
            else
              Atlas::Response.validation_failed("unknown memory action: #{action}")
            end
          end
        end
      end
    end
  end
end
