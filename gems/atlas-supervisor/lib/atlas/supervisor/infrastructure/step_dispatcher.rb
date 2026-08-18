# frozen_string_literal: true

module Atlas
  module Supervisor
    class StepDispatcher
      def self.dispatch(steps, &block)
        return [] if steps.empty?
        return steps.map { |step| block.call(step) } if steps.size == 1

        if async_available?
          results = nil
          Atlas::Runtime::Reactor.run do
            tasks = steps.map do |step|
              Async { block.call(step) }
            end
            results = tasks.map(&:wait)
          end
          results
        else
          steps.map { |step| block.call(step) }
        end
      end

      def self.async_available?
        defined?(Async) && Atlas::Runtime::Reactor.async_available?
      end
    end
  end
end

require "async" if Atlas::Runtime::Reactor.async_available?
