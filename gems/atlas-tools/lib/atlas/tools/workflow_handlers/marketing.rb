# frozen_string_literal: true

require "json"
require "securerandom"
require "time"

module Atlas
  module Tools
    module WorkflowHandlers
      module Marketing
        module_function

        def register(registry)
          registry.register("marketing.publish") { |ctx| publish(ctx) }
          registry.register("marketing.collect_metrics") { |ctx| collect_metrics(ctx) }
          registry.register("marketing.compare_predicted_vs_actual") { |ctx| compare(ctx) }
          registry
        end

        def publish(ctx)
          draft = agent_text(ctx, "draft")
          payload = {
            "published_at" => Time.now.utc.iso8601,
            "url" => "https://example.local/posts/#{SecureRandom.hex(4)}",
            "title" => draft.to_s.lines.first.to_s.strip[0, 80],
            "predicted" => { "engagement_rate" => 0.42, "display_rate" => 0.8 }
          }
          write_json(ctx, "marketing", "publish", payload)
          payload
        end

        def collect_metrics(ctx)
          predicted = ctx.workflow_run.blackboard.dig("marketing", "publish", "predicted") ||
                      ctx.workflow_run.blackboard.dig("marketing", "publish")&.dig("predicted") ||
                      { "engagement_rate" => 0.42, "display_rate" => 0.8 }
          actual = { "engagement_rate" => 0.31, "display_rate" => 0.77 }
          payload = { "predicted" => stringify(predicted), "actual" => actual, "collected_at" => Time.now.utc.iso8601 }
          write_json(ctx, "metrics", "collected", payload)
          payload
        end

        def compare(ctx)
          collected = ctx.workflow_run.blackboard.dig("metrics", "collected") || collect_metrics(ctx)
          predicted = stringify(collected["predicted"] || collected[:predicted] || {})
          actual = stringify(collected["actual"] || collected[:actual] || {})
          delta = {
            "engagement_rate" => delta_for(predicted, actual, "engagement_rate"),
            "display_rate" => delta_for(predicted, actual, "display_rate")
          }
          underperform = delta.values.any? { |value| value.negative? }
          payload = { "delta" => delta, "underperform" => underperform, "predicted" => predicted, "actual" => actual }
          write_json(ctx, "metrics", "comparison", payload)
          ctx.workflow_run.write_blackboard(section: "metrics", key: "underperform", value: underperform)
          payload
        end

        def delta_for(predicted, actual, key)
          (actual[key].to_f - predicted[key].to_f).round(4)
        end

        def agent_text(ctx, step_id)
          output = ctx.workflow_run.step_run(step_id)&.output
          return output["content"] || output[:content] || output.to_s if output.is_a?(Hash)

          output.to_s
        end

        def write_json(ctx, section, key, payload)
          ctx.workflow_run.write_blackboard(section: section, key: key, value: payload)
          ctx.workflow_run.write_blackboard(section: section, key: "#{key}_json", value: JSON.generate(payload))
        end

        def stringify(value)
          value.is_a?(Hash) ? value.transform_keys(&:to_s) : value
        end
      end
    end
  end
end
