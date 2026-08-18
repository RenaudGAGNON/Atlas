# frozen_string_literal: true

module Atlas
  module Mission
    class UpdateBlackboard
      include Atlas::Types::ResultMixin

      def initialize(blackboard_store:)
        @blackboard = blackboard_store
      end

      def call(mission_id:, section:, key:, value:, expected_version: nil)
        @blackboard.write(
          mission_id: mission_id,
          section: section,
          key: key,
          value: value,
          expected_version: expected_version
        )
        entry = @blackboard.read(mission_id: mission_id, section: section, key: key)
        success(entry)
      rescue ConflictError => e
        failure(e)
      end
    end
  end
end
