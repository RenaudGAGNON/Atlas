# frozen_string_literal: true

require "fileutils"
require "json"
require "time"

module Atlas
  module Tools
    module WorkflowHandlers
      module Observability
        module_function

        def register(registry)
          registry.register("obs.ingest_logs") { |ctx| ingest(ctx) }
          registry.register("obs.ingest_logs_and_corrections") { |ctx| ingest(ctx) }
          registry.register("obs.aggregate_token_costs") { |ctx| aggregate_costs(ctx) }
          registry.register("obs.export_trajectory_dataset") { |ctx| export_dataset(ctx) }
          registry
        end

        def ingest(ctx)
          session_id = resolve_session_id(ctx)
          payload = {
            "session_id" => session_id,
            "events" => default_events,
            "corrections" => [
              { "failure" => "tool timeout", "fix" => "retry with backoff" }
            ],
            "ingested_at" => Time.now.utc.iso8601
          }

          if defined?(Atlas::Runtime::SessionMetricsAggregator) && event_store_for(ctx)
            metrics = Atlas::Runtime::SessionMetricsAggregator.new(event_store: event_store_for(ctx))
                                              .call(session_id: session_id)
            payload["metrics"] = metrics.value!.to_h if metrics.success?
          end

          ctx.workflow_run.write_blackboard(section: "obs", key: "ingest", value: payload)
          payload
        end

        def aggregate_costs(ctx)
          if defined?(Atlas::Supervisor::ObservabilityBridge)
            return Atlas::Supervisor::ObservabilityBridge.aggregate(ctx)
          end

          session_id = resolve_session_id(ctx)
          store = event_store_for(ctx)

          if defined?(Atlas::Runtime::SessionMetricsAggregator) && store
            result = Atlas::Runtime::SessionMetricsAggregator.new(event_store: store).call(session_id: session_id)
            if result.success?
              metrics = result.value!
              payload = {
                "total_tokens" => metrics.llm_tokens_est,
                "cost_usd" => (metrics.llm_tokens_est * 0.000002).round(6),
                "cost_per_turn_est" => metrics.cost_per_turn_est,
                "counts_by_kind" => metrics.counts_by_kind,
                "session_id" => session_id
              }
              ctx.workflow_run.write_blackboard(section: "obs", key: "costs", value: payload)
              return payload
            end
          end

          events = ctx.workflow_run.blackboard.dig("obs", "ingest", "events") || default_events
          total = Array(events).sum { |event| event["tokens"].to_i }
          payload = {
            "total_tokens" => total,
            "cost_usd" => (total * 0.000002).round(6),
            "per_step" => Array(events).map do |event|
              {
                "step" => event["step"] || event[:step],
                "tokens" => event["tokens"] || event[:tokens]
              }
            end
          }
          ctx.workflow_run.write_blackboard(section: "obs", key: "costs", value: payload)
          payload
        end

        def export_dataset(ctx)
          run = ctx.workflow_run
          session_id = resolve_session_id(ctx)
          store = event_store_for(ctx)
          if store && defined?(Atlas::Eval::ExportTrajectory)
            begin
              path = Atlas::Eval::ExportTrajectory.from_session_log(
                session_id: session_id,
                event_store: store
              )
              payload = { "path" => path, "session_id" => session_id, "source" => "session_log" }
              run.write_blackboard(section: "obs", key: "export", value: payload)
              return payload
            rescue StandardError
              # fall through to blackboard-based export
            end
          end

          record = {
            "session_id" => session_id,
            "messages" => dataset_messages(run),
            "tool_calls" => dataset_tool_calls(run),
            "scores" => nil,
            "proposals" => run.blackboard.dig("obs", "proposals"),
            "exported_at" => Time.now.utc.iso8601
          }
          path = write_jsonl(session_id, record)
          payload = { "path" => path, "session_id" => session_id }
          run.write_blackboard(section: "obs", key: "export", value: payload)
          payload
        end

        def resolve_session_id(ctx)
          run = ctx.workflow_run
          run.inputs["session_id"] || run.inputs[:session_id] || run.workflow_id.to_s
        end

        def event_store_for(_ctx)
          Thread.current[:atlas_event_store]
        end

        def default_events
          [
            { "step" => "ingest", "tokens" => 120, "level" => "info" },
            { "step" => "classify", "tokens" => 800, "level" => "error", "message" => "tool timeout" },
            { "step" => "aggregate", "tokens" => 60, "level" => "info" }
          ]
        end

        def dataset_messages(run)
          run.step_runs.map do |step_id, step|
            {
              "role" => step_role(step_id),
              "content" => step.output.is_a?(Hash) ? JSON.generate(step.output) : step.output.to_s,
              "step_id" => step_id
            }
          end
        end

        def dataset_tool_calls(run)
          run.step_runs.filter_map do |step_id, step|
            next unless step.output.is_a?(Hash)

            { "name" => step_id, "result" => step.output }
          end
        end

        def step_role(step_id)
          step_id == "classify" ? "assistant" : "tool"
        end

        def write_jsonl(session_id, record)
          dir = File.join(ENV.fetch("ATLAS_HOME", File.expand_path("~/.atlas")), "export", "trajectories")
          FileUtils.mkdir_p(dir)
          path = File.join(dir, "#{session_id}-obs.jsonl")
          File.write(path, "#{JSON.generate(record)}\n")
          path
        end
      end
    end
  end
end
