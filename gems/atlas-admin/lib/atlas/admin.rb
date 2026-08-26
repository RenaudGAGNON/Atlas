# frozen_string_literal: true

require "atlas/types"
require "atlas/response"
require "atlas/mission"
require "atlas/memory"
require "atlas/ports"

require_relative "admin/version"

module Atlas
  module Admin
    class Error < Atlas::Error; end
  end
end

require_relative "admin/infrastructure/bearer_auth"
require_relative "admin/infrastructure/runtime_event_bus"
require_relative "admin/infrastructure/audit_store"
require_relative "admin/infrastructure/chat_web_socket"
require_relative "admin/infrastructure/webrick_server"
require_relative "admin/infrastructure/operator_server"
require_relative "admin/domain/ui_schema"
require_relative "admin/application/mission_view"
require_relative "admin/application/graph_pages"
require_relative "admin/application/app"
