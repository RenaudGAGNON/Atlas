# frozen_string_literal: true

module Atlas
  module CLI
    module MissionNotify
      module_function

      def publish(mission_id:, status:, summary: nil)
        channel_id = ENV["DISCORD_NOTIFY_CHANNEL"]
        return if channel_id.to_s.empty?

        require "atlas/gateway"
        Atlas::Gateway::MissionStatusBus.new.publish(
          mission_id: mission_id,
          status: status,
          channel_id: channel_id,
          summary: summary
        )
      rescue StandardError
        nil
      end
    end
  end
end
