# frozen_string_literal: true

module Atlas
  module Eval
    class EvaluateMission
      include Atlas::Types::ResultMixin

      AXES = %i[completeness tests docs cost quality].freeze
      DEFAULT_THRESHOLD = 0.5
      DEFAULT_WEIGHT = 1.0

      ScoreReport = Data.define(:mission_id, :scores, :weighted_total, :failure_candidates)

      def initialize(threshold: DEFAULT_THRESHOLD, failure_pipeline: nil)
        @threshold = threshold
        @failure_pipeline = failure_pipeline
      end

      def call(mission:, budget: nil, artifacts: {})
        scores = heuristic_scores(mission: mission, budget: budget, artifacts: artifacts)
        weighted = weighted_total(scores)
        candidates = failure_candidates(scores)

        persist_failures!(mission, candidates) if @failure_pipeline && candidates.any?

        success(
          ScoreReport.new(
            mission_id: mission.id,
            scores: scores,
            weighted_total: weighted,
            failure_candidates: candidates
          )
        )
      end

      def self.progress_score(artifacts: {})
        new.send(:progress_score_from, artifacts)
      end

      private

      def heuristic_scores(mission:, budget:, artifacts:)
        completed = mission.step_runs.count(&:done?)
        total = [mission.step_runs.size, 1].max
        completeness = completed.to_f / total

        content = flatten_artifacts(artifacts)
        tests = content.include?("test") || content.include?("spec") ? 0.85 : 0.4
        docs = content.include?("doc") || content.include?("readme") ? 0.8 : 0.45
        cost = budget_remaining_score(budget)
        quality = mission.status == Atlas::Mission::MissionStatus::COMPLETED ? 0.75 : 0.35

        {
          completeness: completeness,
          tests: tests,
          docs: docs,
          cost: cost,
          quality: quality
        }
      end

      def budget_remaining_score(budget)
        return 0.7 unless budget&.mission_budget

        remaining = budget.remaining.to_f
        total = budget.mission_budget.to_f
        [(remaining / total), 1.0].min
      end

      def weighted_total(scores)
        total_weight = AXES.size * DEFAULT_WEIGHT
        sum = scores.values.sum
        (sum / total_weight).round(3)
      end

      def failure_candidates(scores)
        scores.filter_map do |axis, value|
          next if value >= @threshold

          {
            axis: axis,
            score: value,
            draft: "Mission #{axis} score #{value} below threshold #{@threshold}"
          }
        end
      end

      def persist_failures!(mission, candidates)
        project_id = mission.workflow_id || mission.team_id || "default"
        candidates.each do |candidate|
          @failure_pipeline.capture_failure(
            project_id: project_id,
            task_id: mission.id,
            attempt_id: SecureRandom.uuid,
            root_cause: candidate[:draft],
            metadata: { axis: candidate[:axis], score: candidate[:score] }
          )
        end
      end

      def progress_score_from(artifacts)
        content = flatten_artifacts(artifacts)
        tests = content.include?("test") || content.include?("spec") ? 0.85 : 0.4
        docs = content.include?("doc") || content.include?("readme") ? 0.8 : 0.45
        quality = content.length > 10 ? 0.75 : 0.35
        cost = 0.7
        ((tests + docs + quality + cost) / 4.0).round(3)
      end

      def flatten_artifacts(artifacts)
        flatten_values(artifacts).join(" ").downcase
      end

      def flatten_values(obj)
        case obj
        when Hash then obj.values.flat_map { |value| flatten_values(value) }
        when Array then obj.flat_map { |value| flatten_values(value) }
        else [obj.to_s]
        end
      end
    end
  end
end

require "securerandom"
