# frozen_string_literal: true

module Atlas
  module Tools
    module Capabilities
      ALL = %i[
        fs:read fs:write shell:exec shell:cwd
        net:https memory:read memory:write
        mcp:external secrets:mint desktop:control
      ].freeze
    end
  end
end
