# frozen_string_literal: true

require "json"

module AtlasAgentHarness
  # Hermes CLI metrics: usage sidecar, then ~/.hermes/state.db via session_id, then stdout regex.
  # Prefer this over an LLM proxy — Hermes already records input/output tokens + api_call_count.
  module HermesMetrics
    module_function

    def extract(workdir:, stdout: nil)
      text = stdout.to_s
      log = File.join(workdir, "hermes.stdout.log")
      text = File.read(log) if text.empty? && File.file?(log)

      # Prefer summing all phase usage sidecars / sessions when present.
      summed = sum_phase_metrics(workdir)
      return summed if summed

      from_usage_file(workdir) ||
        from_session_db(session_id: parse_session_id(text), workdir: workdir) ||
        from_stdout(text)
    rescue StandardError
      zero_metrics
    end

    def sum_phase_metrics(workdir)
      return nil unless workdir && Dir.exist?(workdir)

      session_file = File.join(workdir, "hermes_sessions.jsonl")
      ids = []
      if File.file?(session_file)
        ids = File.readlines(session_file).filter_map do |line|
          JSON.parse(line)["session_id"]
        rescue StandardError
          nil
        end.uniq
      end
      if ids.empty?
        Dir[File.join(workdir, "hermes*.log")].each do |path|
          ids.concat(File.read(path).to_s.scan(/session_id:\s*([A-Za-z0-9_-]+)/).flatten)
        end
        ids.uniq!
      end
      return nil if ids.size < 2

      parts = ids.filter_map { |sid| from_session_db(session_id: sid, workdir: nil) }
      return nil if parts.empty?

      {
        "llm_tokens" => parts.sum { |m| m["llm_tokens"].to_i },
        "llm_tokens_in" => parts.sum { |m| m["llm_tokens_in"].to_i },
        "llm_tokens_out" => parts.sum { |m| m["llm_tokens_out"].to_i },
        "llm_tokens_cache" => parts.sum { |m| m["llm_tokens_cache"].to_i },
        "llm_rounds" => parts.sum { |m| m["llm_rounds"].to_i },
        "tool_calls" => parts.sum { |m| m["tool_calls"].to_i },
        "session_id" => ids.last
      }
    end

    def from_usage_file(workdir)
      path = %w[hermes_usage.json metrics.json].map { |n| File.join(workdir, n) }.find { |p| File.file?(p) }
      return nil unless path

      data = JSON.parse(File.read(path))
      normalize_usage_hash(data)
    end

    def from_session_db(session_id:, workdir: nil)
      return nil if session_id.to_s.empty?

      row = lookup_session(session_id)
      return nil unless row

      metrics = metrics_from_row(row).merge("session_id" => session_id)
      write_usage_sidecar(workdir, row.merge(session_id: session_id)) if workdir
      metrics
    end

    def from_stdout(text)
      sid = parse_session_id(text)
      {
        "llm_tokens" => parse_int(text, /
          (?:total[_ ]?)?tokens?\s*[:=]\s*(\d+)
          |(\d+)\s+tokens?
        /xi) || 0,
        "llm_rounds" => parse_int(text, /
          (?:tool[_ ]?)?rounds?\s*[:=]\s*(\d+)
          |(?:turns?|iterations?|api[_ ]?calls?)\s*[:=]\s*(\d+)
        /xi) || 0,
        "tool_calls" => parse_int(text, /
          tool[_ ]?calls?\s*[:=]\s*(\d+)
          |(?:called|invoked)\s+(\d+)\s+tools?
        /xi) || 0,
        "session_id" => sid
      }.compact
    end

    def parse_session_id(text)
      m = text.to_s.match(/session_id:\s*([A-Za-z0-9_-]+)/)
      m && m[1]
    end

    def hermes_home
      ENV.fetch("HERMES_HOME", File.expand_path("~/.hermes"))
    end

    def state_db_path
      ENV.fetch("HERMES_STATE_DB", File.join(hermes_home, "state.db"))
    end

    def lookup_session(session_id)
      db_path = state_db_path
      return nil unless File.file?(db_path)

      require "sqlite3"
      db = SQLite3::Database.new(db_path, readonly: true)
      db.results_as_hash = true
      row = db.get_first_row(<<~SQL, [session_id])
        SELECT id, input_tokens, output_tokens, cache_read_tokens, cache_write_tokens,
               reasoning_tokens, tool_call_count, api_call_count, message_count,
               estimated_cost_usd, model, billing_provider
        FROM sessions
        WHERE id = ?
        LIMIT 1
      SQL
      return nil unless row

      {
        input_tokens: row["input_tokens"].to_i,
        output_tokens: row["output_tokens"].to_i,
        cache_read_tokens: row["cache_read_tokens"].to_i,
        cache_write_tokens: row["cache_write_tokens"].to_i,
        reasoning_tokens: row["reasoning_tokens"].to_i,
        tool_call_count: row["tool_call_count"].to_i,
        api_call_count: row["api_call_count"].to_i,
        message_count: row["message_count"].to_i,
        estimated_cost_usd: row["estimated_cost_usd"],
        model: row["model"],
        provider: row["billing_provider"]
      }
    ensure
      db&.close
    end

    def normalize_usage_hash(data)
      input = data["input_tokens"].to_i
      output = data["output_tokens"].to_i
      cache = data["cache_read_tokens"].to_i + data["cache_write_tokens"].to_i
      reasoning = data["reasoning_tokens"].to_i
      billed = input + output + cache + reasoning
      total = data["total_tokens"].to_i
      tokens = [billed, total, data["tokens"].to_i].max
      rounds = (data["api_calls"] || data["api_call_count"] || data["rounds"]).to_i
      tools = (data["tool_calls"] || data["tool_call_count"] || data["tools"]).to_i
      {
        "llm_tokens" => tokens,
        "llm_tokens_in" => input,
        "llm_tokens_out" => output,
        "llm_tokens_cache" => cache,
        "llm_rounds" => rounds,
        "tool_calls" => tools,
        "session_id" => data["session_id"]
      }.compact
    end

    def metrics_from_row(row)
      input = row[:input_tokens].to_i
      output = row[:output_tokens].to_i
      cache = row[:cache_read_tokens].to_i + row[:cache_write_tokens].to_i
      reasoning = row[:reasoning_tokens].to_i
      {
        "llm_tokens" => input + output + cache + reasoning,
        "llm_tokens_in" => input,
        "llm_tokens_out" => output,
        "llm_tokens_cache" => cache,
        "llm_rounds" => row[:api_call_count].to_i,
        "tool_calls" => row[:tool_call_count].to_i
      }
    end

    def write_usage_sidecar(workdir, row)
      return unless workdir && Dir.exist?(workdir)

      payload = {
        "input_tokens" => row[:input_tokens].to_i,
        "output_tokens" => row[:output_tokens].to_i,
        "total_tokens" => row[:input_tokens].to_i + row[:output_tokens].to_i +
                          row[:cache_read_tokens].to_i + row[:cache_write_tokens].to_i +
                          row[:reasoning_tokens].to_i,
        "cache_read_tokens" => row[:cache_read_tokens].to_i,
        "api_calls" => row[:api_call_count].to_i,
        "tool_calls" => row[:tool_call_count].to_i,
        "estimated_cost_usd" => row[:estimated_cost_usd],
        "model" => row[:model],
        "provider" => row[:provider],
        "session_id" => row[:session_id],
        "source" => "hermes_state_db"
      }
      File.write(File.join(workdir, "hermes_usage.json"), JSON.pretty_generate(payload))
    rescue StandardError
      nil
    end

    def zero_metrics
      { "llm_tokens" => 0, "llm_rounds" => 0, "tool_calls" => 0 }
    end

    def parse_int(text, pattern)
      m = text.match(pattern)
      return nil unless m

      m.captures.compact.first&.to_i
    end
    private_class_method :parse_int
  end
end
