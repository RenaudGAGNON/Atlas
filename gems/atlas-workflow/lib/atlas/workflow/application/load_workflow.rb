# frozen_string_literal: true

module Atlas
  module Workflow
    class LoadWorkflow
      include Atlas::Types::ResultMixin

      def initialize(loader: WorkflowYamlLoader.new)
        @loader = loader
      end

      def call(path)
        @loader.load_file(path)
      end

      def call_string(yaml)
        @loader.load_string(yaml)
      end
    end
  end
end
