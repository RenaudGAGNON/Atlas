# frozen_string_literal: true

require "fileutils"
require "json"
require "time"

module Atlas
  module Eval
    class ExportAtroposDataset
      SCHEMA = "atropos.messages.v1"

      include Atlas::Types::ResultMixin

      ExportReport = Data.define(:output_path, :trajectory_id, :reward, :included)

      def call(trajectory_path:, output_path:, min_score: nil)
        rows = parse_trajectory(trajectory_path)
        return failure(Atlas::Types::ValidationError.new("trajectory file empty")) if rows.empty?

        score_row = rows.find { |row| row["scores"] }
        reward = extract_reward(score_row)
        if min_score && reward && reward < min_score.to_f
          return success(
            ExportReport.new(
              output_path: output_path,
              trajectory_id: rows.first["session_id"],
              reward: reward,
              included: false
            )
          )
        end

        record = build_record(rows, score_row, reward)
        FileUtils.mkdir_p(File.dirname(output_path))
        File.write(output_path, "#{JSON.generate(record)}\n")

        success(
          ExportReport.new(
            output_path: output_path,
            trajectory_id: record["trajectory_id"],
            reward: reward,
            included: true
          )
        )
      end

      def self.from_mission(mission, scores:, output_path:, min_score: nil, home: nil)
        trajectory_path = ExportTrajectory.from_mission(mission, scores: scores, home: home)
        new.call(trajectory_path: trajectory_path, output_path: output_path, min_score: min_score)
      end

      private

      def parse_trajectory(path)
        File.readlines(path).map { |line| JSON.parse(line) }
      rescue Errno::ENOENT
        []
      end

      def build_record(rows, score_row, reward)
        {
          "schema" => SCHEMA,
          "trajectory_id" => rows.first["session_id"],
          "messages" => aggregate_messages(rows),
          "tool_calls" => aggregate_tool_calls(rows),
          "reward" => reward,
          "scores" => score_row&.fetch("scores", nil),
          "metadata" => {
            "exported_at" => Time.now.utc.iso8601,
            "export_only" => true
          }
        }
      end

      def aggregate_messages(rows)
        rows.flat_map do |row|
          next [] if row["scores"]

          Array(row["messages"]).map do |message|
            message.transform_keys(&:to_s)
          end
        end
      end

      def aggregate_tool_calls(rows)
        rows.flat_map do |row|
          next [] if row["scores"]

          Array(row["tool_calls"]).map do |call|
            call.transform_keys(&:to_s)
          end
        end
      end

      def extract_reward(score_row)
        scores = score_row&.fetch("scores", nil)
        return nil unless scores.is_a?(Hash)

        scores["weighted_total"] || scores[:weighted_total]
      end
    end
  end
end
