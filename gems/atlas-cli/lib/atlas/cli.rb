# frozen_string_literal: true

require "atlas/types"
require "atlas/response"
require "atlas/tools"
require "atlas/runtime"
require "atlas/workflow"
require "atlas/mission"
require "atlas/team"
require "atlas/supervisor"
require "atlas/swarm"
require "atlas/memory"
require "atlas/context"
require "atlas/router"

require_relative "cli/version"
require_relative "cli/profile"
require_relative "cli/infrastructure/database"
require_relative "cli/infrastructure/env_file"
require_relative "cli/application/setup"
require_relative "cli/application/chat_repl"
require_relative "cli/application/mission_commands"
require_relative "cli/application/gateway_commands"
require_relative "cli/application/gateway_subcommand"
require_relative "cli/application/validate_commands"
require_relative "cli/application/mcp_commands"
require_relative "cli/application/export_commands"
require_relative "cli/application/graph_commands"
require_relative "cli/application/admin_commands"
require_relative "cli/application/swarm_commands"
require_relative "cli/application/replay_commands"
require_relative "cli/application/agent_commands"
require_relative "cli/application/trace_commands"
require_relative "cli/application/session_commands"
require_relative "cli/application/improve_commands"
require_relative "cli/application/rex_commands"
require_relative "cli/application/mission_notify"
require_relative "cli/application/memory_commands"
require_relative "cli/application/skill_commands"
require_relative "cli/application/tool_commands"
require_relative "cli/application/secrets_commands"
require_relative "cli/adapters/thor_cli"

module Atlas
  module CLI
    module_function

    def start(argv = ARGV)
      EnvFile.load!
      Adapters::ThorCLI.start(argv)
    end
  end
end
