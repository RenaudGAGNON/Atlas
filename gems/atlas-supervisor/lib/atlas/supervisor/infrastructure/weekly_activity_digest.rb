# frozen_string_literal: true

module Atlas
  module Supervisor
    # Aggregates SessionMetrics over a time window (default 7 days).
    class WeeklyActivityDigest
      include Atlas::Types::ResultMixin

      Digest = Data.define(
        :since,
        :until_time,
        :session_count,
        :total_tokens_est,
        :avg_cost_per_turn,
        :total_subagents,
        :counts_by_kind,
        :top_roles,
        :sessions,
        :suggestions
      )

      SessionSlice = Data.define(:session_id, :metrics)

      def initialize(event_store:, improve_db: nil)
        @event_store = event_store
        @improve_db = improve_db
        @aggregator = Atlas::Runtime::SessionMetricsAggregator.new(event_store: event_store)
      end

      def call(days: 7, since: nil, until_time: nil)
        until_time ||= Time.now.utc
        since ||= until_time - (days.to_i * 86_400)
        ids = @event_store.session_ids_between(since: since, until_time: until_time)

        slices = ids.filter_map do |sid|
          result = @aggregator.call(session_id: sid)
          next unless result.success?

          SessionSlice.new(session_id: sid, metrics: result.value!)
        end

        counts = Hash.new(0)
        total_tokens = 0
        cost_sum = 0.0
        subagents = 0
        roles = Hash.new(0)

        slices.each do |slice|
          m = slice.metrics
          m.counts_by_kind.each { |k, v| counts[k] += v }
          total_tokens += m.llm_tokens_est.to_i
          cost_sum += m.cost_per_turn_est.to_f
          subagents += m.subagent_count.to_i
        end

        success(
          Digest.new(
            since: since,
            until_time: until_time,
            session_count: slices.length,
            total_tokens_est: total_tokens,
            avg_cost_per_turn: slices.empty? ? 0.0 : (cost_sum / slices.length).round(2),
            total_subagents: subagents,
            counts_by_kind: counts,
            top_roles: roles.sort_by { |_, v| -v }.first(10).to_h,
            sessions: slices.map { |s| { session_id: s.session_id, tokens: s.metrics.llm_tokens_est, cost_per_turn: s.metrics.cost_per_turn_est } },
            suggestions: build_suggestions(total_tokens, cost_sum, slices, counts, subagents)
          )
        )
      end

      def cluster_top_session
        return [] unless @improve_db

        clusterer = FailureClusterer.new(event_store: @event_store)
        top = @event_store.session_ids_between(since: Time.now.utc - 86_400 * 7, until_time: Time.now.utc).first
        return [] unless top

        result = clusterer.call(session_id: top)
        result.success? ? result.value![:clusters] : []
      end

      private

      def build_suggestions(total_tokens, cost_sum, slices, counts, subagents)
        list = []
        avg = slices.empty? ? 0 : cost_sum / slices.length

        if total_tokens > 50_000 || avg > 8_000
          list << {
            axis: "context_cost",
            title: "Réduire le coût de contexte",
            detail: "Tokens estimés=#{total_tokens}, coût/turn moyen=#{avg.round(0)}. Serrer packing volatile / summarize tool_results.",
            kind: "packing.tighten_volatile"
          }
        end

        tool_calls = counts["tool"].to_i
        llm_rounds = counts["llm_round"].to_i
        if llm_rounds > 20 && tool_calls.positive? && (llm_rounds.to_f / [tool_calls, 1].max) > 2.0
          list << {
            axis: "automation",
            title: "Automatiser des tâches répétitives",
            detail: "Ratio llm_round/tool élevé (#{llm_rounds}/#{tool_calls}). Extraire scripts/hooks pour les patterns stables.",
            kind: "info.automate_repetitive_tools"
          }
        end

        if subagents > slices.length * 2 && slices.any?
          list << {
            axis: "automation",
            title: "Limiter la profondeur subagent",
            detail: "Subagents=#{subagents} sur #{slices.length} sessions. Baisser max_subagent_depth si le gain eval est faible.",
            kind: "org.reduce_subagent_depth"
          }
        end

        list << {
          axis: "anticipation",
          title: "Anticiper questions et follow-ups",
          detail: "Enrichir souls/skills avec checklists de clarification (contraintes, critères d’acceptation, artefacts attendus) avant le premier LLM round.",
          kind: "info.anticipate_followups"
        }

        if list.none? { |s| s[:axis] == "context_cost" }
          list.unshift(
            {
              axis: "context_cost",
              title: "Surveiller le packing",
              detail: "Fenêtre calme (tokens=#{total_tokens}). Maintenir AdaptivePacker + overrides si une session dérive.",
              kind: "info.monitor_packing"
            }
          )
        end

        list.concat(rsi_weekly_suggestions(slices))
        list
      end

      def rsi_weekly_suggestions(slices)
        suggestions = []
        return suggestions unless @improve_db

        store = ImprovementProposalStore.new(@improve_db)
        applied = store.list(status: "applied").first(5)
        unless applied.empty?
          suggestions << {
            axis: "rsi",
            title: "Proposals appliqués cette semaine",
            detail: applied.map { |p| "#{p[:kind]} (#{p[:id][0, 8]})" }.join(", "),
            kind: "info.applied_proposals"
          }
        end

        clusters = cluster_top_session
        clusters.first(3).each do |cluster|
          suggestions << {
            axis: "rsi",
            title: "Failure cluster: #{cluster.pattern_id}",
            detail: cluster.description,
            kind: "info.failure_cluster"
          }
        end

        if slices.any? { |s| s.metrics.llm_tokens_est >= 12_000 }
          suggestions << {
            axis: "rsi",
            title: "Sessions à fort token — valider avant apply",
            detail: "Utiliser `atlas improve validate` sur les proposals packing/router avant apply.",
            kind: "info.validate_before_apply"
          }
        end

        suggestions
      end
    end
  end
end
