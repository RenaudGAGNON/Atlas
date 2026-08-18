# frozen_string_literal: true

module Atlas
  module Tools
    module Core
      module_function

      def todo
        Definition.build(:todo) do
          description "Manage a mission-local todo list"

          params do
            required(:action).filled(:string)
            optional(:item).maybe(:string)
          end

          execute do |action:, ctx:, item: nil|
            case action
            when "add"
              ctx.todos << item.to_s
              Atlas::Response.text("Added todo", details: { todos: ctx.todos.dup })
            when "list"
              Atlas::Response.text(ctx.todos.join("\n"), details: { count: ctx.todos.size })
            when "clear"
              ctx.todos.clear
              Atlas::Response.text("Cleared todos")
            else
              Atlas::Response.validation_failed("unknown todo action: #{action}")
            end
          end
        end
      end
    end
  end
end
