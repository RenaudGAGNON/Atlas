# frozen_string_literal: true

require "json"

module Atlas
  module Supervisor
    # Loads eval scores from exported trajectory JSONL (ExportTrajectory output).
    class SessionEvalLoader
      EvalReport = Data.define(:mission_id, :scores, :weighted_total, :failure_candidates)

      def self.load(session_id:, home: nil)
        sid = session_id.to_s
        return nil if sid.empty?

        path = File.join(Atlas::Eval::ExportTrajectory.directory(home: home), "#{sid}.jsonl")
        return nil unless File.file?(path)

        scores_row = nil
        File.foreach(path) do |line|
          next if line.strip.empty?

          row = JSON.parse(line)
          scores = row["scores"]
          next unless scores.is_a?(Hash) && !scores.empty?

          scores_row = scores
        end
        return nil unless scores_row

        failure_candidates = Array(scores_row["failure_candidates"])
        EvalReport.new(
          mission_id: sid,
          scores: symbolize_scores(scores_row["scores"]),
          weighted_total: scores_row["weighted_total"],
          failure_candidates: failure_candidates
        )
      rescue StandardError
        nil
      end

      def self.symbolize_scores(raw)
        return {} unless raw.is_a?(Hash)

        raw.transform_keys(&:to_sym)
      end
      private_class_method :symbolize_scores
    end
  end
end
