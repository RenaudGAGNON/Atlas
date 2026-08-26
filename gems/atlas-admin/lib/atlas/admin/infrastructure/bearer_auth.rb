# frozen_string_literal: true

module Atlas
  module Admin
    # Shared-secret bearer auth for private / small-team operator deployment.
    class BearerAuth
      SCOPES = %w[read write approve admin].freeze

      def initialize(token: ENV.fetch("ATLAS_OPERATOR_TOKEN", nil))
        @token = token.to_s.strip
        @token = nil if @token.empty?
      end

      def enabled?
        !@token.nil?
      end

      def authorized?(request, scope: "read")
        return true unless enabled?

        provided = bearer_from(request)
        return false if provided.nil? || provided.empty?

        secure_compare(provided, @token)
      end

      def challenge
        [401, { "content-type" => "application/json", "www-authenticate" => "Bearer" },
         [JSON.generate({ error: "unauthorized" })]]
      end

      private

      def bearer_from(request)
        header = request.get_header("HTTP_AUTHORIZATION").to_s
        match = header.match(/\ABearer\s+(.+)\z/i)
        return match[1].to_s.strip if match

        # EventSource cannot set Authorization — allow ?token= for SSE/WS.
        q = request.params["token"].to_s.strip
        q.empty? ? nil : q
      end

      def secure_compare(a, b)
        return false unless a.bytesize == b.bytesize

        l = a.unpack("C*")
        r = b.unpack("C*")
        result = 0
        l.zip(r).each { |x, y| result |= x ^ y }
        result.zero?
      end
    end
  end
end
