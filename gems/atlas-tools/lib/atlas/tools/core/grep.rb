# frozen_string_literal: true

require "shellwords"

module Atlas
  module Tools
    module Core
      module_function

      def grep
        Definition.build(:grep) do
          description "Search file contents using ripgrep or grep"
          capability "fs:read", "shell:cwd"

          params do
            required(:pattern).filled(:string)
            optional(:path).maybe(:string)
          end

          execute do |pattern:, ctx:, path: "."|
            policy = ctx.path_policy || PathPolicy.open
            if policy.denied?(path, cwd: ctx.cwd)
              next Atlas::Response.denied("path denied by guardrails: #{path}")
            end

            target = File.expand_path(path, ctx.cwd)
            cmd = if system("which rg > /dev/null 2>&1")
                    ["rg", "--no-heading", "--line-number", pattern, target]
                  else
                    ["grep", "-rn", pattern, target]
                  end
            output = `#{Shellwords.shelljoin(cmd)} 2>&1`
            Atlas::Response.text(output, details: { pattern: pattern, path: target })
          end
        end
      end
    end
  end
end
