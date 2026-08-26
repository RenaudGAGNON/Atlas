# frozen_string_literal: true

require "yaml"

module Atlas
  module Runtime
    class ExecuteTools
      include Atlas::Types::ResultMixin

      DEFAULT_CONCURRENCY = 5

      def initialize(concurrency: nil, force_sequential: nil, policy_gate: nil)
        @concurrency = resolve_concurrency(concurrency)
        @force_sequential = resolve_sequential(force_sequential)
        @policy_gate = policy_gate
      end

      def call(tool_calls:, tool_registry:)
        return success([]) if tool_calls.empty?

        ordered = tool_calls.each_with_index.map { |call, index| [index, call] }
        sequential = @force_sequential || deny_parallel?(tool_calls, tool_registry)

        results = if sequential || !async_available?
                    execute_sequential(ordered, tool_registry)
                  else
                    execute_parallel(ordered, tool_registry)
                  end

        success(results.sort_by { |entry| entry[:index] }.map { |entry| entry.except(:index) })
      rescue StandardError => e
        failure(e)
      end

      def async_available?
        defined?(Async::Semaphore)
      end

      def concurrency
        @concurrency
      end

      def force_sequential?
        @force_sequential
      end

      private

      def resolve_concurrency(override)
        return override.to_i if override && override.to_i.positive?

        env = ENV.fetch("ATLAS_TOOLS_CONCURRENCY", nil)
        return env.to_i if env && env.to_i.positive?

        yaml = yaml_tools_config[:concurrency] || yaml_tools_config["concurrency"]
        return yaml.to_i if yaml && yaml.to_i.positive?

        DEFAULT_CONCURRENCY
      end

      def resolve_sequential(override)
        return !!override unless override.nil?

        env = ENV.fetch("ATLAS_TOOLS_SEQUENTIAL", nil)
        return true if env == "1" || env.to_s.casecmp("true").zero?

        yaml = yaml_tools_config[:sequential] || yaml_tools_config["sequential"]
        !!yaml
      end

      def yaml_tools_config
        @yaml_tools_config ||= begin
          path = File.expand_path("../../../../../../config/atlas.yml", __dir__)
          return {} unless File.file?(path)

          raw = YAML.safe_load_file(path, symbolize_names: true) || {}
          raw[:tools] || raw["tools"] || {}
        rescue StandardError
          {}
        end
      end

      def deny_parallel?(tool_calls, tool_registry)
        gate = @policy_gate || tool_registry&.policy_gate
        return false unless gate.respond_to?(:parallel_allowed?)

        caps = tool_calls.flat_map do |call|
          definition = tool_registry&.definition_for(call[:name] || call["name"])
          Array(definition&.capabilities)
        end
        !gate.parallel_allowed?(capabilities: caps)
      end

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
