# frozen_string_literal: true

module Atlas
  module Mission
    class BlackboardEntry
      attr_reader :mission_id, :section, :key, :value, :version, :updated_at

      def initialize(mission_id:, section:, key:, value:, version: 1, updated_at: nil)
        @mission_id = mission_id.is_a?(Atlas::Types::MissionId) ? mission_id : Atlas::Types::MissionId.new(mission_id)
        @section = section.to_s
        @key = key.to_s
        @value = value
        @version = version.to_i
        @updated_at = updated_at || Time.now.utc
        freeze
      end

      def to_h
        {
          mission_id: mission_id.to_s,
          section: section,
          key: key,
          value: value,
          version: version,
          updated_at: updated_at.iso8601
        }
      end
    end
  end
end
