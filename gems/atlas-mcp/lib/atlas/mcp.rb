# frozen_string_literal: true

require "atlas/types"
require "atlas/response"
require "atlas/tools"

require_relative "mcp/version"

require_relative "mcp/domain/error"
require_relative "mcp/infrastructure/stdio_client"
require_relative "mcp/infrastructure/http_client"
require_relative "mcp/infrastructure/auth_policy"
require_relative "mcp/infrastructure/config_loader"
require_relative "mcp/application/register_external_tools"
require_relative "mcp/application/register_mcp_surface"
require_relative "mcp/infrastructure/stdio_server"
require_relative "mcp/application/host"
