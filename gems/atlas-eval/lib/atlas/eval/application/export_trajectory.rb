# frozen_string_literal: true

require "fileutils"
require "json"
require "time"

module Atlas
  module Eval
    class ExportTrajectory
      def initialize(home: nil)
        @home = home
      end

      def call(session_id:, steps: [], scores: nil, messages: nil, tool_calls: nil)
        sid = session_id.to_s
        raise Atlas::Types::ValidationError, "session_id required" if sid.empty?

        dir = self.class.directory(home: @home)
        FileUtils.mkdir_p(dir)
        path = File.join(dir, "#{sid}.jsonl")

        records = if messages || tool_calls
                    [record(session_id: sid, messages: Array(messages), tool_calls: Array(tool_calls), scores: scores)]
                  else
                    step_records(sid, steps) + score_records(sid, scores)
                  end

        File.write(path, records.map { |row| "#{JSON.generate(row)}\n" }.join)
        path
      end

      def self.directory(home: nil)
        base = home || ENV.fetch("ATLAS_HOME", File.expand_path("~/.atlas"))
        File.join(base, "export", "trajectories")
      end

      def self.from_mission(mission, scores: nil, home: nil)
        steps = Array(mission.step_runs).map do |step|
          payload = step.payload.is_a?(Hash) ? step.payload : {}
          output = payload["output"] || payload[:output] || payload
          {
            messages: [{
              "role" => step.step_type.to_s,
              "content" => output.is_a?(String) ? output : JSON.generate(output),
              "step_id" => step.step_id
            }],
            tool_calls: tool_calls_for(step, output)
          }
        end
        new(home: home).call(session_id: mission.id, steps: steps, scores: scores)
      end

      # Export append-only session log (EPIC-45) to trajectory JSONL.
      def self.from_session_log(session_id:, event_store:, home: nil, source: nil)
        query = Atlas::Runtime::SessionLogQuery.new(event_store: event_store)
        result = query.call(session_id: session_id, source: source)
        raise result.failure if result.failure?

        sid = session_id.to_s
        dir = directory(home: home)
        FileUtils.mkdir_p(dir)
        path = File.join(dir, "#{sid}.session_log.jsonl")
        lines = result.value![:records].map do |rec|
          JSON.generate(
            "session_id" => sid,
            "seq" => rec[:seq],
            "time" => rec[:time],
            "source" => rec[:source],
            "turn_id" => rec[:turn_id],
            "payload" => stringify_nested(rec[:payload]),
            "exported_at" => Time.now.utc.iso8601
          )
        end
        File.write(path, "#{lines.join("\n")}\n")
        path
      end

      def self.tool_calls_for(step, output)
        return [] unless step.step_type.to_s == "tool"

        [{ "name" => step.step_id, "result" => output }]
      end

      def self.stringify_nested(value)
        case value
        when Hash then value.transform_keys(&:to_s).transform_values { |v| stringify_nested(v) }
        when Array then value.map { |v| stringify_nested(v) }
        else value
        end
      end

      private

      def step_records(session_id, steps)
        Array(steps).each_with_index.map do |step, index|
          payload = stringify(step)
          record(
            session_id: session_id,
            turn: index + 1,
            messages: Array(payload["messages"] || payload[:messages]),
            tool_calls: Array(payload["tool_calls"] || payload[:tool_calls]),
            scores: nil
          )
        end
      end

      def score_records(session_id, scores)
        return [] if scores.nil?

        [record(session_id: session_id, turn: nil, messages: [], tool_calls: [], scores: stringify(scores))]
      end

      def record(session_id:, messages:, tool_calls:, scores:, turn: nil)
        {
          "session_id" => session_id,
          "turn" => turn,
          "messages" => messages,
          "tool_calls" => tool_calls,
          "scores" => scores,
          "exported_at" => Time.now.utc.iso8601
        }
      end

      def stringify(value)
        case value
        when Hash then value.transform_keys(&:to_s)
        else value
        end
      end
    end
  end
end
