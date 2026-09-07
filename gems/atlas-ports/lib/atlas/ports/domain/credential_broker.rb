# frozen_string_literal: true

module Atlas
  module Ports
    # Host-side secret mint / proxy (EPIC-53). Never inject long-lived secrets into the guest.
    module CredentialBroker
      Handle = Data.define(:id, :scope, :expires_at, :metadata)

      def mint(scope:, action_digest:, agent_id:)
        raise NotImplementedError, "#{self.class}#mint"
      end

      def proxy(kind:, params:, handle:)
        raise NotImplementedError, "#{self.class}#proxy"
      end

      def scopes_for(agent_id:)
        raise NotImplementedError, "#{self.class}#scopes_for"
      end
    end
  end
end
