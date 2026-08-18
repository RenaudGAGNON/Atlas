# frozen_string_literal: true

module Atlas
  module Ports
    module CheckpointStore
      def save(mission_id:, payload:)
        raise NotImplementedError, "#{self.class}#save"
      end

      def load(mission_id:, checkpoint_id:)
        raise NotImplementedError, "#{self.class}#load"
      end

      def latest(mission_id:)
        raise NotImplementedError, "#{self.class}#latest"
      end
    end
  end
end
