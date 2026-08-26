# frozen_string_literal: true

module Atlas
  module Gateway
    class PairingPolicy
      include Atlas::Ports::ChannelAuth

      def initialize(allowed_users:, pairing_enabled: true, pairing_code: "ATLAS-PAIR")
        @allowed_users = allowed_users.map(&:to_s)
        @pairing_enabled = pairing_enabled
        @pairing_code = pairing_code
      end

      def authorized?(user_id:, channel_id: nil, surface: nil)
        @allowed_users.include?(user_id.to_s)
      end

      def try_pair(user_id:, content:)
        return false unless @pairing_enabled
        return false unless content.to_s.strip == @pairing_code.to_s

        id = user_id.to_s
        @allowed_users << id unless @allowed_users.include?(id)
        true
      end

      def rejection_message(user_id:)
        if @pairing_enabled
          <<~MSG.strip
            You are not paired with this Atlas bot (user #{user_id}).

            Reply with the pairing code **#{@pairing_code}** to pair this process,
            then add `#{user_id}` to `allowed_users` in config/gateway/discord.yml to persist.
          MSG
        else
          "Access denied. Your Discord user ID (#{user_id}) is not on the allowlist."
        end
      end
    end
  end
end
