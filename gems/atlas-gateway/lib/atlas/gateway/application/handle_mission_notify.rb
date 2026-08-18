# frozen_string_literal: true

module Atlas
  module Gateway
    class HandleMissionNotify
      include Atlas::Types::ResultMixin

      def initialize(adapter:)
        @adapter = adapter
      end

      def call(channel_id:, mission_id:, status:, summary: nil)
        content = ["Mission #{mission_id}: #{status}"]
        content << summary if summary && !summary.to_s.empty?
        @adapter.send_message(channel_id: channel_id, content: content.join("\n"))
        success(notified: true)
      end
    end
  end
end
