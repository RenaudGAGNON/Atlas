# frozen_string_literal: true

module Atlas
  module Tools
    module Core
      module_function

      def skill
        Definition.build(:skill) do
          description "Load skill instructions by name (progressive disclosure)"
          capability "memory:read"

          params do
            required(:name).filled(:string)
          end

          execute do |name:, ctx:|
            catalog = Atlas::Context::SkillCatalog.new
            body = catalog.load_body(name)
            unless body
              return Atlas::Response.validation_failed("Unknown skill: #{name}")
            end

            Atlas::Response.text(body, details: { skill: name })
          end
        end
      end
    end
  end
end
