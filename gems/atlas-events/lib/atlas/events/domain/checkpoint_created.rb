# frozen_string_literal: true

module Atlas
  module Events
    class CheckpointCreated < Base
      attribute :mission_id, Types::String
      attribute :checkpoint_id, Types::String
      attribute :label, Types::String.optional.default(nil)
    end
  end
end
