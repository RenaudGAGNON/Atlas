# frozen_string_literal: true

require "yaml"

require "atlas/types"
require "atlas/ports"

require_relative "plugins/version"
require_relative "plugin/registry"
require_relative "plugin"
require_relative "plugins/infrastructure/loader"
require_relative "plugins/infrastructure/registrar"

module Atlas
  module Plugins
    class Error < Atlas::Error; end
  end
end
