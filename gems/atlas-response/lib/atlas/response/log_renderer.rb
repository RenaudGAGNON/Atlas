# frozen_string_literal: true

require "json"

module Atlas
  module Response
    class LogRenderer
      def render(response, extra: {})
        payload = response.as_json.merge(extra.transform_keys(&:to_s))
        JSON.generate(payload)
      end
    end
  end
end
