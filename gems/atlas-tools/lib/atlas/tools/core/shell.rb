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
            policy = ctx.path_policy || PathPolicy.open
            allow_hosts = ctx.allow_hosts
            if ShellFilter.blocked?(command, allow_hosts: allow_hosts, path_policy: policy, cwd: ctx.cwd)
              next Atlas::Response.denied("blocked command pattern: #{command}")
            end

            needs_approval = ShellFilter.requires_approval?(
              command,
              allow_hosts: allow_hosts,
              path_policy: policy,
              cwd: ctx.cwd
            )
            approved = ctx.shell_approval.approve?(
              command: command,
              context: { cwd: ctx.cwd, risky: needs_approval }
            )
            if approved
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
