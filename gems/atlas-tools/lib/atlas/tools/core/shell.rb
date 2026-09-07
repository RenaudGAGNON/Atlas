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

            if ctx.taint_tracker
              taint = ctx.taint_tracker.observe(tool: "shell", params: { command: command }, context: ctx)
              if taint[:enforce] && taint[:decision] != :allow
                next Atlas::Response.denied("taint policy: #{taint[:reason]}")
              end
            end

            needs_approval = ShellFilter.requires_approval?(
              command,
              allow_hosts: allow_hosts,
              path_policy: policy,
              cwd: ctx.cwd
            )
            approval_context = { cwd: ctx.cwd, risky: needs_approval }
            approved =
              if ctx.policy_action_digest
                # PolicyGate already created/resolved a durable request for this call.
                approval_context[:digest] = ctx.policy_action_digest
                approval_context[:action_digest] = ctx.policy_action_digest
                ctx.shell_approval.approve?(command: command, context: approval_context)
              elsif ctx.shell_approval.is_a?(ShellApproval::Callback)
                ctx.shell_approval.approve?(command: command, context: approval_context)
              elsif needs_approval
                ctx.shell_approval.approve?(command: command, context: approval_context)
              else
                true
              end
            unless approved
              request_id = ctx.shell_approval.respond_to?(:last_request_id) ? ctx.shell_approval.last_request_id : nil
              msg = if request_id
                      "Shell command awaiting approval (request #{request_id}): #{command}"
                    else
                      "Shell command denied: #{command}"
                    end
              next Atlas::Response.build do |r|
                r.text msg
                r.code Atlas::Response::Codes::TOOL_DENIED, details: { approval_request_id: request_id }
              end
            end

            runner = ctx.sandbox_runner || Sandbox::HostRunner.new
            result = runner.exec(
              command: command,
              cwd: ctx.cwd,
              env: {},
              network_env: ctx.network_env || {}
            )
            unless result.ok
              next Atlas::Response.denied(result.reason || "sandbox denied")
            end

            output = [result.stdout, result.stderr].reject { |s| s.to_s.strip.empty? }.join("\n").strip
            Atlas::Response.text(
              output,
              details: { command: command, exit_status: result.exit_status, isolation: runner.isolation_kind }
            )
          end
        end
      end
    end
  end
end
