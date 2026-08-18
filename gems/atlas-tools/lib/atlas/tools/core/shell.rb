# frozen_string_literal: true

module Atlas
  module Tools
    module Core
      module_function

      def shell
        Definition.build(:shell) do
          description "Execute a shell command (requires approval for dangerous commands)"
          capability "shell:exec"

          params do
            required(:command).filled(:string)
          end

          execute do |command:, ctx:|
            if ctx.shell_approval.approve?(command: command, context: { cwd: ctx.cwd })
              output = Dir.chdir(ctx.cwd) { `#{command} 2>&1` }
              Atlas::Response.text(
                output.strip,
                details: { command: command, exit_status: $CHILD_STATUS&.exitstatus }
              )
            else
              Atlas::Response.build do |r|
                r.text "Shell command denied: #{command}"
                r.code Atlas::Response::Codes::TOOL_DENIED
              end
            end
          end
        end
      end
    end
  end
end
