# frozen_string_literal: true

module Atlas
  module Validator
    class ValidateRegistry
      include Atlas::Types::ResultMixin

      def initialize(registry: Atlas::Tools::Boot.default_registry)
        @registry = registry
      end

      def call
        results = @registry.definitions.map { |definition| validate_definition(definition) }
        errors = results.reject { |r| r[:ok] }

        errors.empty? ? success(results: results) : failure(errors)
      end

      private

      def validate_definition(definition)
        issues = []
        issues << "missing description" if definition.description.to_s.strip.empty?
        issues << "missing params schema" unless definition.schema
        issues << "missing executor" unless definition.executor

        dangerous = definition.capabilities.intersect?(
          %w[shell:exec fs:write net:https]
        )
        issues << "dangerous tool missing capabilities" if dangerous && definition.capabilities.empty?

        { name: definition.name, ok: issues.empty?, issues: issues }
      end
    end
  end
end
