# frozen_string_literal: true

module Atlas
  module Ports
    module BlackboardStore
      def read(mission_id:, section:, key:)
        raise NotImplementedError, "#{self.class}#read"
      end

      def write(mission_id:, section:, key:, value:, expected_version: nil)
        raise NotImplementedError, "#{self.class}#write"
      end

      def list_keys(mission_id:, section: nil)
        raise NotImplementedError, "#{self.class}#list_keys"
      end

      def snapshot(mission_id:)
        raise NotImplementedError, "#{self.class}#snapshot"
      end
    end
  end
end
