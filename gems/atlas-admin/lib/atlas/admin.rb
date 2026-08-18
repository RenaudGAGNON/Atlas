# frozen_string_literal: true

require "atlas/types"
require "atlas/response"
require "atlas/mission"
require "atlas/memory"

require_relative "admin/version"

module Atlas
  module Admin
    class Error < Atlas::Error; end
  end
end

require_relative "admin/application/mission_view"
require_relative "admin/application/graph_pages"
require_relative "admin/application/app"
require_relative "admin/infrastructure/webrick_server"
