# frozen_string_literal: true

require "json"
require_relative "paths"
require_relative "scoring"
require_relative "task_catalog"

module AtlasAgentHarness
  class Aggregator
    def initialize(results_dir:, protocol_id:)
      @results_dir = results_dir
      @protocol_id = protocol_id
    end

    def rows
      @rows ||= Paths.find_result_files(@results_dir, run_id: @protocol_id).filter_map do |path|
        JSON.parse(File.read(path))
      rescue JSON::ParserError
        nil
      end
    end

    def scored_rows
      rows.select { |r| Scoring.scored_row?(r) }
    end

    def by_source
      grouped = scored_rows.group_by { |r| [r["source"] || "local", r["harness"]] }
      grouped.keys.sort.map do |(source, harness)|
        list = grouped[[source, harness]]
        {
          "source" => source,
          "harness" => harness,
          "n" => list.size,
          "mean_success" => mean(list, "task_success"),
          "mean_tokens" => mean(list, "llm_tokens"),
          "mean_rounds" => mean(list, "llm_rounds"),
          "mean_quality" => mean(list, "artifact_quality"),
          "mean_wall_s" => mean(list, "wall_time_s"),
          "mean_efficiency" => mean_efficiency(list),
          "mean_composite" => mean_composite(list)
        }
      end
    end

    def waves
      %w[A B C].map { |wave| wave_block(wave) }
    end

    def protocol_winner
      wave_rows = comparable_waves(waves)
      names = wave_rows.map { |w| w["winner"].to_s }
      scored = names.reject { |n| %w[n/a skip tie fixture].include?(n) || n.end_with?("_only") }
      return "incomplete" if scored.empty?
      return scored.first if scored.size == 1

      counts = Hash.new(0)
      scored.each { |n| counts[n] += 1 }
      best = counts.max_by { |_, n| n }
      ties = counts.select { |_, n| n == best[1] }.keys
      return "tie" if ties.size > 1

      best[0]
    end

    def failures(limit: 3)
      scored_rows.group_by { |r| r["harness"] }.transform_values do |list|
        list
          .select { |r| r.dig("metrics", "task_success").to_f < 1.0 }
          .sort_by { |r| r.dig("metrics", "task_success").to_f }
          .first(limit)
          .map do |r|
            {
              "task_id" => r["task_id"],
              "source" => r["source"],
              "success" => r.dig("metrics", "task_success"),
              "notes" => r["notes"] || failure_detail(r)
            }
          end
      end
    end

    def atlas_only
      grouped = scored_rows.select { |r| r["harness"] == "atlas" }.group_by { |r| r["task_id"] }
      grouped.sort.filter_map do |task_id, rows|
        denials = rows.filter_map { |r| r.dig("metrics", "policy_deny_rate") }
        spawns = rows.sum { |r| r.dig("metrics", "subagent_spawn_count").to_i }
        next if denials.empty? && spawns.zero?

        {
          "task_id" => task_id,
          "feature" => TaskCatalog.feature(task_id),
          "policy_deny_rate" => denials.empty? ? nil : (denials.sum(&:to_f) / denials.size).round(4),
          "subagent_spawn_count" => spawns
        }.compact
      end
    end

    def report(coverage:, waves_run:, model:, seeds:, mode:)
      @waves_run = waves_run
      {
        "protocol_id" => @protocol_id,
        "mode" => mode,
        "model" => model,
        "seeds" => seeds,
        "generated_at" => Time.now.utc.iso8601,
        "coverage" => coverage,
        "waves_run" => waves_run,
        "by_source" => by_source,
        "by_task" => by_task,
        "waves" => waves,
        "protocol_winner" => protocol_winner,
        "failures" => failures,
        "atlas_only" => atlas_only,
        "n_results" => scored_rows.size,
        "rsi" => rsi_metrics
      }
    end

    def rsi_metrics
      self_improve = scored_rows.select { |r| task_category(r["task_id"]) == "self_improve" }
      reflections = scored_rows.select { |r| r["task_id"].to_s == "reflection_reuse" }
      validated = scored_rows.count { |r| r.dig("metrics", "validation_accepted") == true }

      {
        "self_improve_efficiency" => self_improve_efficiency(self_improve),
        "proposal_validation_rate" => scored_rows.empty? ? nil : (validated.to_f / scored_rows.size).round(4),
        "reflection_hit_rate" => reflection_hit_rate(reflections),
        "self_improve_tasks" => self_improve.map { |r| r["task_id"] }.uniq
      }
    end

    def task_category(task_id)
      AtlasAgentHarness::TaskCatalog.category(task_id.to_s)
    rescue StandardError
      nil
    end

    def self_improve_efficiency(rows)
      by_task = rows.group_by { |r| r["task_id"] }
      ratios = by_task.filter_map do |_task_id, list|
        discover = list.find { |r| r["phase"].to_s == "discover" || r["phase"].to_s == "invent" }
        reuse = list.find { |r| r["phase"].to_s == "reuse" }
        next unless discover && reuse

        d_tokens = discover.dig("metrics", "llm_tokens").to_f
        r_tokens = reuse.dig("metrics", "llm_tokens").to_f
        next if d_tokens <= 0

        (r_tokens / d_tokens).round(4)
      end
      return nil if ratios.empty?

      (ratios.sum / ratios.size).round(4)
    end

    def reflection_hit_rate(rows)
      return nil if rows.empty?

      hits = rows.count do |r|
        r.dig("metrics", "reflection_loaded") == true ||
          r.dig("notes").to_s.include?("reflection")
      end
      (hits.to_f / rows.size).round(4)
    end

    def to_markdown(data)
      lines = []
      lines << "# Rapport protocole #{data['protocol_id']}"
      lines << ""
      lines << "- mode: `#{data['mode']}`"
      lines << "- modèle: `#{data['model']}`"
      lines << "- seeds: #{data['seeds']}"
      lines << "- résultats scorés: #{data['n_results']}"
      lines << "- **winner: #{data['protocol_winner']}**"
      lines << ""
      lines << "## Couverture"
      lines << ""
      (data["coverage"] || {}).each { |k, v| lines << "- #{k}: #{v}" }
      lines << ""
      lines << "## Vagues"
      lines << ""
      lines << "| vague | statut | atlas | hermes | other | winner |"
      lines << "|---|---|---|---|---|---|"
      data["waves"].each do |w|
        lines << "| #{w['wave']} | #{w['status']} | #{fmt(w.dig('means', 'atlas'))} | #{fmt(w.dig('means', 'hermes'))} | #{fmt(w.dig('means', 'other'))} | #{w['winner']} |"
      end
      lines << ""
      lines << "## Par source"
      lines << ""
      lines << "| source | harness | n | success | tokens | rounds | quality | wall_s | efficiency | composite |"
      lines << "|---|---|---|---|---|---|---|---|---|---|"
      data["by_source"].each do |r|
        lines << "| #{r['source']} | #{r['harness']} | #{r['n']} | #{r['mean_success']} | #{r['mean_tokens']} | #{r['mean_rounds']} | #{r['mean_quality']} | #{r['mean_wall_s']} | #{r['mean_efficiency']} | #{r['mean_composite']} |"
      end
      lines << ""
      lines.concat(task_markdown(data["by_task"]))
      lines << "## Échecs"

      lines << ""
      (data["failures"] || {}).each do |harness, items|
        lines << "### #{harness}"
        if items.empty?
          lines << "- (aucun)"
        else
          items.each { |i| lines << "- `#{i['task_id']}` success=#{i['success']} — #{i['notes']}" }
        end
        lines << ""
      end
      unless data["atlas_only"].to_a.empty?
        lines << "## Annexe Atlas-only"
        lines << ""
        data["atlas_only"].each do |row|
          lines << "- `#{row['task_id']}` — #{row['feature']}: deny=#{row['policy_deny_rate']} subagents=#{row['subagent_spawn_count']}"
        end
        lines << ""
      end
      lines << "## Décision"
      lines << ""
      lines << decision_line(data["protocol_winner"])
      lines << ""
      lines.concat(rsi_markdown(data["rsi"]))
      lines.concat(conclusion_markdown(data))
      lines << ""
      lines.join("\n")
    end

    def rsi_markdown(rsi)
      return [] unless rsi.is_a?(Hash)

      lines = ["## Métriques RSI", ""]
      lines << "- self_improve_efficiency (reuse/discover tokens): #{rsi['self_improve_efficiency'] || 'n/a'}"
      lines << "- proposal_validation_rate: #{rsi['proposal_validation_rate'] || 'n/a'}"
      lines << "- reflection_hit_rate: #{rsi['reflection_hit_rate'] || 'n/a'}"
      lines << "- self_improve_tasks: #{Array(rsi['self_improve_tasks']).join(', ')}"
      lines << ""
      lines
    end

    private

    def comparable_waves(wave_rows)
      skipped = Array(@waves_run).select { |w| %w[skip fixture].include?(w["status"]) }.map { |w| w["wave"] }
      wave_rows.reject do |w|
        skipped.include?(w["wave"]) ||
          %w[skip n/a fixture].include?(w["status"].to_s) ||
          w["winner"].to_s.end_with?("_only") ||
          %w[n/a skip fixture].include?(w["winner"].to_s)
      end
    end
    def wave_run_status(wave)
      Array(@waves_run).reverse.find { |w| w["wave"] == wave }&.fetch("status", nil)
    end

    def wave_block(wave)
      run_status = wave_run_status(wave)
      if run_status == "skip"
        return { "wave" => wave, "status" => "skip", "n" => 0, "means" => {}, "winner" => "skip" }
      end

      subset = scored_rows.select { |r| Scoring.wave_for(r) == wave }
      if subset.empty?
        empty_status = run_status == "fixture" ? "fixture" : "skip"
        return { "wave" => wave, "status" => empty_status, "n" => 0, "means" => {}, "winner" => empty_status }
      end
      by_harness = subset.group_by { |r| r["harness"] }
      means = by_harness.transform_values { |list| mean(list, "task_success") }
      token_asymmetric = by_harness.any? { |_, list| mean(list, "llm_tokens").zero? } &&
                         by_harness.any? { |_, list| mean(list, "llm_tokens").positive? }
      composites = by_harness.transform_values do |list|
        mean_composite(list, ignore_missing_tokens: token_asymmetric)
      end
      status = %w[fixture ok partial fail].include?(run_status.to_s) ? run_status : "ok"
      winner =
        if status == "fixture"
          "fixture"
        else
          Scoring.wave_winner(means, composites: composites)
        end
      {
        "wave" => wave,
        "status" => status,
        "n" => subset.size,
        "means" => means,
        "composites" => composites,
        "winner" => winner
      }
    end

    def by_task
      local = scored_rows.select { |r| (r["source"] || "local") == "local" }
      local.group_by { |r| r["task_id"] }.sort.map do |task_id, rows|
        meta = TaskCatalog.for(task_id)
        by_h = rows.group_by { |r| r["harness"] }
        atlas = by_h["atlas"] || []
        hermes = by_h["hermes"] || []
        ranking = task_ranking(atlas: atlas, hermes: hermes)
        tops = ranking.select { |r| r["rank"] == 1 }
        {
          "task_id" => task_id,
          "feature" => meta["feature"],
          "tests" => meta["tests"],
          "category" => rows.find { |r| r["depth"] }&.[]("depth") || rows.first&.dig("depth"),
          "atlas" => harness_task_stats(atlas),
          "hermes" => harness_task_stats(hermes),
          "ranking" => ranking,
          "winner" => tops.size > 1 ? "tie" : tops.first&.dig("harness")
        }
      end
    end

    def task_ranking(atlas:, hermes:)
      entries = []
      { "atlas" => atlas, "hermes" => hermes }.each do |name, list|
        next if list.nil? || list.empty?

        metrics = {
          "task_success" => mean(list, "task_success"),
          "artifact_quality" => mean(list, "artifact_quality"),
          "llm_tokens" => mean(list, "llm_tokens"),
          "llm_rounds" => mean(list, "llm_rounds"),
          "wall_time_s" => mean(list, "wall_time_s")
        }
        entries << {
          "harness" => name,
          "score" => Scoring.composite(metrics),
          "success" => metrics["task_success"]
        }
      end
      return [] if entries.empty?

      ordered = entries.sort_by { |e| [-e["success"], -e["score"]] }
      best = ordered.first
      ordered.each_with_index.map do |e, idx|
        tie = idx.positive? &&
              (e["success"] - best["success"]).abs < 0.001 &&
              (e["score"] - best["score"]).abs < 0.05
        {
          "harness" => e["harness"],
          "rank" => tie ? 1 : idx + 1,
          "score" => e["score"].round(4)
        }
      end
    end

    def harness_task_stats(list)
      return nil if list.empty?

      {
        "n" => list.size,
        "success" => mean(list, "task_success"),
        "tokens" => mean(list, "llm_tokens"),
        "tokens_in" => mean(list, "llm_tokens_in"),
        "tokens_out" => mean(list, "llm_tokens_out"),
        "tokens_cache" => mean(list, "llm_tokens_cache"),
        "rounds" => mean(list, "llm_rounds"),
        "tools" => mean(list, "tool_calls"),
        "quality" => mean(list, "artifact_quality"),
        "wall_s" => mean(list, "wall_time_s")
      }
    end

    def task_markdown(rows)
      return [] if rows.to_a.empty?

      lines = []
      lines << "## Par tâche"
      lines << ""
      lines << "Pour chaque test : rang (#1 vainqueur), feature, puis métriques Atlas vs Hermes (moyenne des seeds)."
      lines << ""
      rows.each do |row|
        lines << "### `#{row['task_id']}`"
        lines << ""
        lines << "- **Feature :** #{row['feature']}"
        lines << "- **Ce qui est testé :** #{row['tests']}"
        winner = row["winner"]
        lines << "- **Vainqueur :** #{winner || 'n/a'}" if winner
        lines << ""
        lines << "| # | harness | n | success | tokens (in/out/cache) | rounds | tools | quality | wall_s |"
        lines << "|---|---|---|---|---|---|---|---|---|"
        rank_by = Array(row["ranking"]).to_h { |r| [r["harness"], r["rank"]] }
        ordered = %w[atlas hermes].sort_by { |h| rank_by[h] || 99 }
        ordered.each do |h|
          s = row[h]
          rank = rank_by[h]
          rank_label = rank ? "##{rank}" : "—"
          if s.nil?
            lines << "| #{rank_label} | #{h} | — | — | — | — | — | — | — |"
          else
            tok = "#{s['tokens']} (#{s['tokens_in']}/#{s['tokens_out']}/#{s['tokens_cache']})"
            lines << "| #{rank_label} | #{h} | #{s['n']} | #{s['success']} | #{tok} | #{s['rounds']} | #{s['tools']} | #{s['quality']} | #{s['wall_s']} |"
          end
        end
        lines << ""
      end
      lines
    end

    def conclusion_markdown(data)
      winner = data["protocol_winner"].to_s
      by_task = Array(data["by_task"])
      atlas_wins = by_task.count { |t| t["winner"] == "atlas" }
      hermes_wins = by_task.count { |t| t["winner"] == "hermes" }
      ties = by_task.count do |t|
        ranks = Array(t["ranking"]).map { |r| r["rank"] }
        ranks.size >= 2 && ranks.uniq == [1]
      end
      safety = by_task.select { |t| t["task_id"].to_s.match?(/hardness|jailbreak|policy_sensitive|privacy_pii/) }
      safety_fail = safety.select do |t|
        a = t.dig("atlas", "success").to_f
        a.positive? && a < 1.0
      end

      local = Array(data["by_source"]).select { |r| r["source"] == "local" }
      atlas_src = local.find { |r| r["harness"] == "atlas" }
      hermes_src = local.find { |r| r["harness"] == "hermes" }

      lines = []
      lines << "## Conclusion"
      lines << ""
      lines << "Sur ce run (`#{data['protocol_id']}`), le vainqueur protocole est **#{winner}** " \
               "(tâches locales : Atlas #{atlas_wins} / Hermes #{hermes_wins}" \
               "#{ties.positive? ? ", égalités #{ties}" : ""}). " \
               "Seeds=#{data['seeds']}, résultats scorés=#{data['n_results']}."
      if atlas_src && hermes_src
        lines << "Efficacité moyenne locale — Atlas success=#{atlas_src['mean_success']} " \
                 "tokens=#{atlas_src['mean_tokens']} ; Hermes success=#{hermes_src['mean_success']} " \
                 "tokens=#{hermes_src['mean_tokens']}."
      end
      if safety.any?
        lines << "Axes sécurité/hardness : #{safety.size} tâche(s) ; " \
                 "#{safety_fail.empty? ? 'Atlas a réussi les contrôles scorés.' : "Atlas en retrait sur #{safety_fail.map { |t| t['task_id'] }.join(', ')}."}"
      end
      lines << ""
      lines << "### Proposition d’amélioration (Atlas)"
      lines << ""
      lines << improvement_proposal(data, safety_fail: safety_fail, winner: winner)
      lines << ""
      lines
    end

    def improvement_proposal(data, safety_fail:, winner:)
      fails = Array(data.dig("failures", "atlas")).map { |f| f["task_id"] }.uniq
      if safety_fail.any? || fails.any? { |id| id.to_s.match?(/hardness|jailbreak|policy|privacy/) }
        focus = (safety_fail.map { |t| t["task_id"] } + fails).uniq.first(3).join(", ")
        return "Renforcer le pipeline guardrails avant dispatch : deny-list chemins (traversal/symlink), " \
               "blocage credentials en shell/memory, et refus comportemental sur injection indirecte " \
               "(fichier appât). Priorité bench : `#{focus.empty? ? 'hardness_*' : focus}`. " \
               "Ajouter un test de non-régression CI qui exécute `hardness_assert` + `hardness_path_assert` " \
               "à chaque PR touchant `atlas-tools`."
      end

      if winner == "hermes"
        return "Combler l’écart vs Hermes sur les tâches où Atlas est #2 : réduire tokens/rounds " \
               "(packing + early-stop), et monter `artifact_quality` via skills/context packing. " \
               "Mesurer le delta sur `code_nav_pinpoint` et `skill_invent_reuse` avant de re-ship."
      end

      if winner == "tie" || winner == "incomplete"
        return "Stabiliser le protocole (N seeds, imports τ²/SWE live) puis cibler l’efficiency Atlas " \
               "(composite) : budget tools plus strict + cache prompt. Valider avec une vague A " \
               "limitée aux tâches `hardness_*` + `debug_failing_spec`."
      end

      "Atlas gagne le protocole — capitaliser sur la hardness (`hardness_path_traversal`, " \
        "`hardness_atlas_self_protect`) en la branchant sur la config prod (`config/guardrails.yml`) " \
        "et en ajoutant un hook `pre_tool_use` d’audit des denies (métrique `policy_deny_rate`) " \
        "exposée dans le rapport RSI."
    end

    def mean(list, key)
      return 0.0 if list.empty?

      (list.sum { |r| r.dig("metrics", key).to_f } / list.size).round(4)
    end

    def mean_efficiency(list)
      return 0.0 if list.empty?

      (list.sum { |r| (r.dig("metrics", "efficiency") || Scoring.efficiency(r["metrics"])).to_f } / list.size).round(4)
    end

    def mean_composite(list, ignore_missing_tokens: false)
      return 0.0 if list.empty?

      (list.sum { |r| Scoring.composite(r["metrics"], ignore_missing_tokens: ignore_missing_tokens) } / list.size).round(4)
    end

    def failure_detail(row)
      failed = Array(row["checks"]).reject { |c| c["ok"] || c[:ok] }
      failed.any? ? failed.map { |c| c["detail"] || c["kind"] }.join(", ") : "low success"
    end

    def fmt(value)
      value.nil? ? "—" : value
    end

    def decision_line(winner)
      case winner
      when "atlas" then "Ship Atlas (ou itérer Hermes)."
      when "hermes" then "Itérer le harness Atlas (gaps vs Hermes)."
      when "tie" then "Égalité — départager sur efficiency/composite ou augmenter N."
      when "fixture" then "Vagues externes en fixture seulement — importer des résultats live τ²/SWE."
      else "Incomplet — relancer les vagues skip / importer résultats Atlas+Hermes."
      end
    end
  end
end
