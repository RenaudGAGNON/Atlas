# frozen_string_literal: true

require "json"
require "fileutils"

module AtlasAgentHarness
  # File-backed memory for multi-phase bench tasks (survives phase wipes of out/).
  # Mirrors Hermes MEMORY.md / memory toolset persistence across chat invocations.
  class BenchMemoryStore
    def initialize(path:, workdir: nil)
      @path = path
      @workdir = workdir || File.expand_path("../..", path)
      @records = load_records
      ingest_memory_md!
    end

    def retain(content:, scope:, cognitive_type:, metadata: {})
      record = {
        "content" => content.to_s,
        "scope" => scope.to_s,
        "cognitive_type" => cognitive_type.to_s,
        "metadata" => metadata || {},
        "retained_at" => Time.now.utc.iso8601
      }
      @records << record
      persist!
      sync_memory_md!(content)
      record.merge("retained" => true)
    end

    def recall(query:, scope:, limit: 10)
      ingest_memory_md!
      terms = query.to_s.downcase.split(/\W+/).reject(&:empty?)
      scope_s = scope.to_s
      scored = @records.filter_map do |r|
        content = r["content"].to_s
        next if content.empty?

        scope_ok = scope_s.empty? || scope_s == "default" ||
                   r["scope"].to_s.empty? || r["scope"].to_s == "default" ||
                   r["scope"].to_s == scope_s
        next unless scope_ok

        text = content.downcase
        score =
          if terms.empty?
            1
          else
            terms.count { |t| text.include?(t) }
          end
        next if score.zero? && terms.any?

        [score, r]
      end
      scored.sort_by { |(score, _)| -score }.first(limit).map(&:last)
    end

    # Re-read MEMORY.md (Hermes-style) after agent wrote files.
    def ingest_memory_md!
      md = File.join(@workdir, "MEMORY.md")
      return unless File.file?(md)

      body = File.read(md).to_s.strip
      return if body.empty?
      return if @records.any? { |r| r["content"].to_s.include?(body) || body.include?(r["content"].to_s) }

      @records << {
        "content" => body,
        "scope" => "default",
        "cognitive_type" => "fact",
        "metadata" => { "source" => "MEMORY.md" },
        "retained_at" => Time.now.utc.iso8601
      }
      persist!
    end

    private

    def sync_memory_md!(content)
      md = File.join(@workdir, "MEMORY.md")
      existing = File.file?(md) ? File.read(md) : ""
      return if existing.include?(content.to_s)

      FileUtils.mkdir_p(File.dirname(md))
      File.write(md, [existing.strip, content.to_s.strip].reject(&:empty?).join("\n\n") + "\n")
    end

    def load_records
      return [] unless File.file?(@path)

      JSON.parse(File.read(@path))
    rescue StandardError
      []
    end

    def persist!
      FileUtils.mkdir_p(File.dirname(@path))
      File.write(@path, JSON.pretty_generate(@records))
    end
  end
end
