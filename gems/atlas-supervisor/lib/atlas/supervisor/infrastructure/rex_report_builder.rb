# frozen_string_literal: true

require "time"

module Atlas
  module Supervisor
    # Builds a weekly REX markdown report from a WeeklyActivityDigest.
    class RexReportBuilder
      include Atlas::Types::ResultMixin

      def initialize(llm_provider: nil)
        @llm_provider = llm_provider
      end

      def call(digest:, week_label: nil)
        label = week_label || iso_week_label(digest.until_time)
        body = deterministic_report(digest, label)
        body = polish_with_llm(body, digest) if @llm_provider
        success(week_label: label, markdown: body, suggestions: digest.suggestions)
      end

      private

      def iso_week_label(time)
        time.strftime("%G-W%V")
      end

      def deterministic_report(digest, label)
        suggestions = digest.suggestions
        by_axis = suggestions.group_by { |s| s[:axis] }

        <<~MD
          # REX Atlas — semaine #{label}

          **Période** : #{digest.since.utc.iso8601} → #{digest.until_time.utc.iso8601}  
          **Sessions** : #{digest.session_count} · **Tokens est.** : #{digest.total_tokens_est} · **Coût/turn moy.** : #{digest.avg_cost_per_turn} · **Subagents** : #{digest.total_subagents}

          ## Synthèse d'activité

          | Kind | Count |
          |------|------:|
          #{digest.counts_by_kind.sort_by { |k, _| k }.map { |k, v| "| `#{k}` | #{v} |" }.join("\n")}

          ## 1. Construction de contexte (coûts)

          #{section_bullets(by_axis["context_cost"])}

          ## 2. Automatisation (moins d'appels LLM)

          #{section_bullets(by_axis["automation"])}

          ## 3. Anticipation (itérations plus complètes)

          #{section_bullets(by_axis["anticipation"])}

          ## Suggestions actionnables

          #{suggestions.map.with_index(1) { |s, i| "#{i}. **#{s[:title]}** (`#{s[:kind]}`) — #{s[:detail]}" }.join("\n")}

          ## Sessions échantillon

          #{digest.sessions.first(15).map { |s| "- `#{s[:session_id]}` tokens=#{s[:tokens]} cost/turn=#{s[:cost_per_turn]}" }.join("\n")}

          ---
          *Généré par Atlas Weekly REX (EPIC-41). Revue humaine requise avant merge.*
        MD
      end

      def section_bullets(items)
        items = Array(items)
        return "_Aucune alerte forte sur cet axe cette semaine._" if items.empty?

        items.map { |s| "- **#{s[:title]}** — #{s[:detail]}" }.join("\n")
      end

      def polish_with_llm(markdown, digest)
        prompt = <<~PROMPT
          Tu es l'agent REX Atlas. Améliore le rapport markdown suivant sans inventer de chiffres.
          Garde les 3 sections (contexte/coûts, automatisation, anticipation).
          Sois concis, en français, ton postmortem ingénierie.

          DIGEST JSON:
          sessions=#{digest.session_count} tokens=#{digest.total_tokens_est}

          RAPPORT:
          #{markdown}
        PROMPT

        response = @llm_provider.complete(
          messages: [
            { role: :system, content: "Tu rédiges des REX techniques Atlas." },
            { role: :user, content: prompt }
          ],
          model: "gpt-4o-mini",
          tools: []
        )
        text = response.is_a?(Hash) ? response[:content].to_s : response.to_s
        text.strip.empty? ? markdown : text
      rescue StandardError
        markdown
      end
    end
  end
end
