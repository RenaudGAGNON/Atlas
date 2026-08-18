# frozen_string_literal: true

module Atlas
  module Runtime
    class ExecuteTools
      include Atlas::Types::ResultMixin

      DEFAULT_CONCURRENCY = 5

      def initialize(concurrency: DEFAULT_CONCURRENCY)
        @concurrency = concurrency
      end

      def call(tool_calls:, tool_registry:)
        return success([]) if tool_calls.empty?

        ordered = tool_calls.each_with_index.map { |call, index| [index, call] }

        results = if async_available?
                    execute_parallel(ordered, tool_registry)
                  else
                    execute_sequential(ordered, tool_registry)
                  end

        success(results.sort_by { |entry| entry[:index] }.map { |entry| entry.except(:index) })
      rescue StandardError => e
        failure(e)
      end

      def async_available?
        defined?(Async::Semaphore)
      end

      private

      def execute_sequential(ordered, tool_registry)
        ordered.map do |index, call|
          build_result(index, call, invoke_tool(tool_registry, call))
        end
      end

      def execute_parallel(ordered, tool_registry)
        results = []
        semaphore = Async::Semaphore.new(@concurrency)

        Async do
          ordered.each do |index, call|
            semaphore.async do
              results << build_result(index, call, invoke_tool(tool_registry, call))
            end
          end
        end.wait

        results
      end

      def invoke_tool(tool_registry, call)
        tool = tool_registry.fetch(call[:name])
        raise Atlas::Types::NotFoundError, "tool not found: #{call[:name]}" unless tool

        arguments = parse_arguments(call[:arguments])
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        raw_output = tool.call(arguments: arguments)
        output = serialize_output(raw_output)
        duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round

        { output: output, duration_ms: duration_ms, success: true }
      rescue StandardError => e
        { output: { error: e.message }, duration_ms: nil, success: false }
      end

      def parse_arguments(raw)
        return raw if raw.is_a?(Hash)
        return {} if raw.nil? || raw.to_s.empty?

        JSON.parse(raw.to_s, symbolize_names: true)
      rescue JSON::ParserError
        {}
      end

      def serialize_output(output)
        return output.to_h if defined?(Atlas::Response::ResponseObject) && output.is_a?(Atlas::Response::ResponseObject)

        output
      end

      def build_result(index, call, invocation)
        {
          index: index,
          tool_call_id: call[:id],
          name: call[:name],
          content: invocation[:output].to_json,
          success: invocation[:success],
          duration_ms: invocation[:duration_ms]
        }
      end
    end
  end
end
