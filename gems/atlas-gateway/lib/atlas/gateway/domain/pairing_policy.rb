# frozen_string_literal: true

module Atlas
  module Gateway
    class PairingPolicy
      def initialize(allowed_users:, pairing_enabled: true, pairing_code: "ATLAS-PAIR")
        @allowed_users = allowed_users.map(&:to_s)
        @pairing_enabled = pairing_enabled
        @pairing_code = pairing_code
      end

      def authorized?(user_id:)
        @allowed_users.include?(user_id.to_s)
      end

      def rejection_message(user_id:)
        if @pairing_enabled
          <<~MSG.strip
            You are not paired with this Atlas bot (user #{user_id}).

            Ask the operator to add your Discord user ID to `allowed_users` in config/gateway/discord.yml,
            or share pairing code: **#{@pairing_code}**
          MSG
        else
          "Access denied. Your Discord user ID (#{user_id}) is not on the allowlist."
        end
      end
    end
  end
end
