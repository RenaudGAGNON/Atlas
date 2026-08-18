# frozen_string_literal: true

module Atlas
  module Workflow
    class HandlerRegistry
      include Atlas::Types::ResultMixin

      HandlerContext = Data.define(:workflow_run, :step, :inputs)

      def initialize
        @handlers = {}
      end

      def register(name, &block)
        @handlers[name.to_s] = block
        self
      end

      def registered?(name)
        @handlers.key?(name.to_s)
      end

      def call(name, workflow_run:, step:, inputs: {})
        handler = @handlers[name.to_s]
        return failure(Atlas::Types::NotFoundError.new("handler not registered: #{name}")) unless handler

        context = HandlerContext.new(workflow_run: workflow_run, step: step, inputs: inputs)
        success(handler.call(context))
      rescue StandardError => e
        failure(e)
      end
    end
  end
end
