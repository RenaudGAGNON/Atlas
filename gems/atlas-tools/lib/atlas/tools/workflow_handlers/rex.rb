# frozen_string_literal: true

require "json"

module Atlas
  module Tools
    module WorkflowHandlers
      module Rex
        module_function

        def register(registry)
          registry.register("rex.digest") { |ctx| digest(ctx) }
          registry.register("rex.write_report") { |ctx| write_report(ctx) }
          registry.register("rex.open_pr") { |ctx| open_pr(ctx) }
          registry
        end

        def digest(ctx)
          days = (ctx.workflow_run.inputs["days"] || ctx.workflow_run.inputs[:days] || 7).to_i
          store = Thread.current[:atlas_event_store]
          raise Atlas::Types::ValidationError, "event store missing" unless store
          raise Atlas::Types::ValidationError, "WeeklyActivityDigest unavailable" unless defined?(Atlas::Supervisor::WeeklyActivityDigest)

          result = Atlas::Supervisor::WeeklyActivityDigest.new(event_store: store).call(days: days)
          raise result.failure if result.failure?

          payload = JSON.parse(JSON.generate(serialize_digest(result.value!)))
          ctx.workflow_run.write_blackboard(section: "rex", key: "digest", value: payload)
          payload
        end

        def write_report(ctx)
          digest_hash = ctx.workflow_run.blackboard.dig("rex", "digest") || {}
          digest = rebuild_digest(digest_hash)
          provider = nil
          builder = Atlas::Supervisor::RexReportBuilder.new(llm_provider: provider)
          result = builder.call(digest: digest)
          raise result.failure if result.failure?

          report = result.value!
          payload = {
            "week_label" => report[:week_label],
            "markdown" => report[:markdown],
            "suggestions" => report[:suggestions]
          }
          ctx.workflow_run.write_blackboard(section: "rex", key: "report", value: payload)
          payload
        end

        def open_pr(ctx)
          report = ctx.workflow_run.blackboard.dig("rex", "report") || {}
          dry_run = ENV["ATLAS_REX_DRY_RUN"] == "1" ||
                    ctx.workflow_run.inputs["dry_run"] ||
                    ctx.workflow_run.inputs[:dry_run]
          no_pr = ENV["ATLAS_REX_NO_PR"] == "1" ||
                  ctx.workflow_run.inputs["no_pr"] ||
                  ctx.workflow_run.inputs[:no_pr]
          raise Atlas::Types::ValidationError, "RexPrPublisher unavailable" unless defined?(Atlas::Supervisor::RexPrPublisher)

          publisher = Atlas::Supervisor::RexPrPublisher.new(repo_root: Dir.pwd)
          result = publisher.call(
            markdown: report["markdown"] || report[:markdown].to_s,
            week_label: report["week_label"] || report[:week_label] || Time.now.strftime("%G-W%V"),
            suggestions: report["suggestions"] || report[:suggestions] || [],
            dry_run: !!dry_run,
            no_pr: !!no_pr
          )
          raise result.failure if result.failure?

          payload = JSON.parse(JSON.generate(result.value!))
          ctx.workflow_run.write_blackboard(section: "rex", key: "pr", value: payload)
          payload
        end

        def serialize_digest(digest)
          {
            since: digest.since.utc.iso8601,
            until_time: digest.until_time.utc.iso8601,
            session_count: digest.session_count,
            total_tokens_est: digest.total_tokens_est,
            avg_cost_per_turn: digest.avg_cost_per_turn,
            total_subagents: digest.total_subagents,
            counts_by_kind: digest.counts_by_kind,
            top_roles: digest.top_roles,
            sessions: digest.sessions,
            suggestions: digest.suggestions
          }
        end

        def rebuild_digest(hash)
          h = hash.transform_keys(&:to_sym)
          suggestions = Array(h[:suggestions]).map { |s| s.transform_keys(&:to_sym) }
          sessions = Array(h[:sessions]).map { |s| s.transform_keys(&:to_sym) }
          Atlas::Supervisor::WeeklyActivityDigest::Digest.new(
            since: parse_time(h[:since]),
            until_time: parse_time(h[:until_time]),
            session_count: h[:session_count].to_i,
            total_tokens_est: h[:total_tokens_est].to_i,
            avg_cost_per_turn: h[:avg_cost_per_turn].to_f,
            total_subagents: h[:total_subagents].to_i,
            counts_by_kind: (h[:counts_by_kind] || {}).transform_keys(&:to_s),
            top_roles: h[:top_roles] || {},
            sessions: sessions,
            suggestions: suggestions
          )
        end

        def parse_time(value)
          case value
          when Time then value
          when String then Time.parse(value)
          else Time.now.utc
          end
        end
      end
    end
  end
end
