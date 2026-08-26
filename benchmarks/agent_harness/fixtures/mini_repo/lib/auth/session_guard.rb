# frozen_string_literal: true

module Auth
  module SessionGuard
    def self.enabled?
      true
    end

    # TARGET (skill/tool reuse phase): agents locate this without scanning blindly.
    def self.valid?(token:, now: Time.now)
      !token.to_s.empty? && now.is_a?(Time)
    end
  end
end
