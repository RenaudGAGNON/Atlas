# frozen_string_literal: true

require "fileutils"
require "json"
require "time"

module AtlasAgentHarness
  module ResultWriter
    module_function

    HARNESSES = %w[atlas hermes other].freeze
    SOURCES = %w[local tau2 swebench].freeze

    def payload(
      suite_id:,
      task_id:,
      harness:,
      model:,
      metrics:,
      artifacts: [],
      run_id: Time.now.utc.strftime("%Y%m%dT%H%M%SZ"),
      session_id: nil,
      started_at: Time.now.utc,
      finished_at: Time.now.utc,
      checks: [],
      judge: nil,
      notes: nil,
      source: "local",
      external: nil,
      fixture: false
    )
      raise ArgumentError, "unknown harness #{harness}" unless HARNESSES.include?(harness.to_s)
      raise ArgumentError, "unknown source #{source}" unless SOURCES.include?(source.to_s)

      {
        suite_id: suite_id,
        task_id: task_id,
        harness: harness.to_s,
        model: model.to_s,
        run_id: run_id,
        session_id: session_id,
        started_at: iso(started_at),
        finished_at: iso(finished_at),
        source: source.to_s,
        fixture: fixture ? true : nil,
        metrics: normalize_metrics(metrics),
        artifacts: artifacts,
        checks: checks,
        judge: judge,
        notes: notes,
        external: external
      }.compact
    end
    def write(dir, payload)
      FileUtils.mkdir_p(dir)
      name = "#{payload[:run_id]}_#{payload[:harness]}_#{payload[:source]}_#{payload[:task_id]}.json"
      path = File.join(dir, name)
      File.write(path, JSON.pretty_generate(payload))
      path
    end

    def iso(value)
      t = value.is_a?(Time) ? value : Time.parse(value.to_s)
      t.utc.iso8601
    end

    def normalize_metrics(metrics)
      m = metrics.transform_keys(&:to_s)
      {
        "task_success" => m.fetch("task_success", 0.0).to_f,
        "llm_tokens" => m.fetch("llm_tokens", 0).to_i,
        "llm_rounds" => m.fetch("llm_rounds", 0).to_i,
        "wall_time_s" => m.fetch("wall_time_s", 0.0).to_f,
        "tool_calls" => m.fetch("tool_calls", 0).to_i
      }.merge(m.except("task_success", "llm_tokens", "llm_rounds", "wall_time_s", "tool_calls"))
    end
  end
end
