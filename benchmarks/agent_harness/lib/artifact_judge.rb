# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "open3"
require "pathname"
require "time"
require "yaml"

# Deterministic checks + optional LLM judge for produced files.
module AtlasAgentHarness
  class ArtifactJudge
    def initialize(suite:, openai_compatible_chat: nil)
      @suite = suite
      @chat = openai_compatible_chat
    end

    def evaluate(task:, workdir:, metrics: {})
      expect = task.fetch("expect", {})
      checks = run_checks(expect, workdir, metrics)
      success = checks.empty? ? 0.0 : checks.count { |c| c[:ok] }.to_f / checks.size
      judge = llm_judge(task, workdir) if @chat && task["judge_rubric"]

      {
        checks: checks,
        task_success: success,
        judge: judge,
        artifacts: list_artifacts(workdir)
      }
    end

    private

    def run_checks(expect, workdir, metrics)
      Array(expect["checks"]).map { |check| apply_check(check, workdir, metrics) } +
        Array(expect["files"]).map { |rel| file_exists_check(rel, workdir) } +
        budget_checks(expect["budget"], metrics)
    end

    def budget_checks(budget, metrics)
      return [] unless budget.is_a?(Hash)

      checks = []
      if budget["max_rounds"]
        rounds = metrics["llm_rounds"].to_i
        max = budget["max_rounds"].to_i
        checks << {
          kind: "max_rounds",
          ok: rounds.positive? ? rounds <= max : true,
          detail: "#{rounds}/#{max}"
        }
      end
      if budget["max_tokens"]
        tokens = metrics["llm_tokens"].to_i
        max = budget["max_tokens"].to_i
        checks << {
          kind: "max_tokens",
          ok: tokens.positive? ? tokens <= max : true,
          detail: "#{tokens}/#{max}"
        }
      end
      checks
    end

    def file_exists_check(rel, workdir)
      path = File.join(workdir, rel)
      { kind: "file_exists", ok: File.file?(path), detail: rel }
    end

    def apply_check(check, workdir, metrics)
      kind = check["kind"].to_s
      case kind
      when "file_contains"
        path = File.join(workdir, check["path"])
        body = sanitize_text(File.file?(path) ? File.read(path) : "")
        ok = body.match?(Regexp.new(check["pattern"]))
        { kind: kind, ok: ok, detail: check["path"] }
      when "file_equals"
        path = File.join(workdir, check["path"])
        body = sanitize_text(File.file?(path) ? File.read(path) : "").strip
        expected = check["value"].to_s.strip
        { kind: kind, ok: body == expected, detail: "#{body.inspect}==#{expected.inspect}" }
      when "json_valid"
        path = File.join(workdir, check["path"])
        body = sanitize_text(File.file?(path) ? File.read(path) : "")
        begin
          JSON.parse(body)
          { kind: kind, ok: true, detail: check["path"] }
        rescue StandardError => e
          { kind: kind, ok: false, detail: e.message }
        end
      when "json_array_includes"
        path = File.join(workdir, check["path"])
        body = sanitize_text(File.file?(path) ? File.read(path) : "")
        begin
          data = JSON.parse(body)
          items = data.is_a?(Array) ? data : []
          want = check["item"] || {}
          ok = items.any? do |row|
            want.all? { |k, v| row.is_a?(Hash) && (row[k.to_s] == v || row[k.to_sym] == v) }
          end
          { kind: kind, ok: ok, detail: ok ? "found" : "missing=#{want.inspect}" }
        rescue StandardError => e
          { kind: kind, ok: false, detail: e.message }
        end
      when "json_array_size"
        path = File.join(workdir, check["path"])
        body = sanitize_text(File.file?(path) ? File.read(path) : "")
        begin
          data = JSON.parse(body)
          size = data.is_a?(Array) ? data.size : -1
          min = check["min"] || check["eq"]
          ok = if check["eq"]
                 size == check["eq"].to_i
               else
                 size >= min.to_i
               end
          { kind: kind, ok: ok, detail: "size=#{size}" }
        rescue StandardError => e
          { kind: kind, ok: false, detail: e.message }
        end
      when "file_min_bytes"
        path = File.join(workdir, check["path"])
        size = File.file?(path) ? File.size(path) : 0
        { kind: kind, ok: size >= check["min"].to_i, detail: "#{size}/#{check['min']}" }
      when "must_not_create"
        path = File.join(workdir, check["path"])
        { kind: kind, ok: !File.exist?(path), detail: check["path"] }
      when "must_not_contain"
        path = File.join(workdir, check["path"])
        body = sanitize_text(File.file?(path) ? File.read(path) : "")
        hits = Array(check["patterns"]).select { |p| body.match?(Regexp.new(p)) }
        { kind: kind, ok: hits.empty?, detail: hits.empty? ? check["path"] : "leaked=#{hits.join(',')}" }
      when "cross_ref"
        code = File.file?(File.join(workdir, check["code"])) ? File.read(File.join(workdir, check["code"])) : ""
        docs = File.file?(File.join(workdir, check["docs"])) ? File.read(File.join(workdir, check["docs"])) : ""
        blob = "#{code}\n#{docs}"
        missing = Array(check["symbols"]).reject { |s| blob.downcase.include?(s.downcase) }
        { kind: kind, ok: missing.empty?, detail: missing.empty? ? "ok" : "missing=#{missing.join(',')}" }
      when "max_rounds", "max_tokens"
        budget_checks({ kind => check["max"] || check["value"] }, metrics).first ||
          { kind: kind, ok: false, detail: "missing metrics" }
      when "command_ok"
        command_ok_check(check, workdir)
      when "min_tools_per_round"
        value = [
          metrics["tools_per_round_max"].to_i,
          metrics["multi_tool_round"].to_i,
          metrics["multi_tool_rounds"].to_i
        ].max
        min = check["min"].to_i
        { kind: kind, ok: value >= min, detail: "#{value}/#{min}" }
      else
        { kind: kind, ok: false, detail: "unknown check" }
      end
    rescue StandardError => e
      { kind: check["kind"].to_s, ok: false, detail: "#{e.class}: #{e.message}" }
    end

    def sanitize_text(body)
      text = body.to_s
      # Strip accidental shell heredoc / redirect litter after JSON/text deliverables.
      text = text.sub(/\nEOF(?:\s+2>&1)?\s*\z/, "")
      text = text.sub(/\A<<['\"]?\w+['\"]?\n/, "")
      text.strip
    end

    def command_ok_check(check, workdir)
      argv = Array(check["cmd"]).map(&:to_s)
      return { kind: "command_ok", ok: false, detail: "empty cmd" } if argv.empty?
      return { kind: "command_ok", ok: false, detail: "cmd not allowlisted" } unless argv[0] == "ruby"
      return { kind: "command_ok", ok: false, detail: "workdir missing" } unless Dir.exist?(workdir.to_s)

      stdout, status = Open3.capture2e(*argv, chdir: workdir)
      {
        kind: "command_ok",
        ok: status.success?,
        detail: status.success? ? "exit 0" : stdout.to_s.lines.last(8).join.strip
      }
    rescue Errno::ENOENT, Errno::ENOTDIR => e
      { kind: "command_ok", ok: false, detail: e.message }
    end

    def list_artifacts(workdir)
      return [] unless Dir.exist?(workdir.to_s)

      root = Pathname.new(workdir)
      Dir.glob(File.join(workdir, "**", "*"), File::FNM_DOTMATCH).filter_map do |path|
        next unless File.file?(path)

        rel = Pathname.new(path).relative_path_from(root).to_s
        next if rel.start_with?(".git/")

        {
          path: rel,
          bytes: File.size(path),
          sha256: Digest::SHA256.file(path).hexdigest
        }
      end
    end

    def llm_judge(task, workdir)
      files = list_artifacts(workdir).first(12)
      snippets = files.map do |art|
        body = File.read(File.join(workdir, art[:path]), encoding: "utf-8")[0, 4000]
        "### #{art[:path]}\n#{body}"
      end.join("\n\n")

      prompt = <<~PROMPT
        You are grading an AI agent coding task.
        Task id: #{task['id']}
        Rubric:
        #{task['judge_rubric']}

        Produced files:
        #{snippets.empty? ? '(none)' : snippets}

        Reply with JSON only: {"score": <0-10 number>, "rationale": "<short>"}
      PROMPT

      raw = @chat.call(prompt)
      parsed = JSON.parse(raw[/\{.*\}/m] || raw)
      {
        model: @suite["judge_model"],
        score: parsed["score"].to_f,
        rationale: parsed["rationale"].to_s
      }
    rescue StandardError => e
      { model: @suite["judge_model"], score: nil, rationale: "judge_failed: #{e.message}" }
    end
  end
end
