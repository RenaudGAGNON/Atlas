# frozen_string_literal: true

require "zeitwerk"

require "atlas/types"
require "atlas/ports"
require "atlas/events"

# Eager-load Result helpers before application use cases reference ResultMixin.
Atlas::Types.const_get(:Result)

module Atlas
  module Runtime
  end
end

gem_root = File.expand_path("../..", __dir__)

loader = Zeitwerk::Loader.new
loader.tag = "atlas-runtime"
loader.inflector = Zeitwerk::GemInflector.new(File.join(gem_root, "atlas-runtime.gemspec"))
loader.push_dir(File.join(__dir__, "runtime/domain"), namespace: Atlas::Runtime)
loader.push_dir(File.join(__dir__, "runtime/application"), namespace: Atlas::Runtime)
loader.push_dir(File.join(__dir__, "runtime/infrastructure"), namespace: Atlas::Runtime)
loader.ignore(File.join(__dir__, "runtime/domain/events"))
loader.setup

require "dry/types"
require "dry/struct"
require "json"
require "securerandom"

module Atlas
  module Runtime
    Types = Dry.Types(default: :strict)

    class Error < Atlas::Error; end
  end
end

require_relative "runtime/domain/events/base"
require_relative "runtime/domain/events/state_transitioned"
require_relative "runtime/domain/events/span_recorded"
require_relative "runtime/domain/events/session_log_recorded"
require_relative "runtime/fsm"
