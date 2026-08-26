# frozen_string_literal: true

module Atlas
  module Tools
    module Core
      module_function

      def patch_file
        Definition.build(:patch_file) do
          description "Apply a unified diff patch to a file"
          capability "fs:write", "fs:read"

          params do
            required(:path).filled(:string)
            required(:patch).filled(:string)
          end

          execute do |path:, patch:, ctx:|
            policy = ctx.path_policy || PathPolicy.open
            unless policy.writable?(path, cwd: ctx.cwd)
              next Atlas::Response.denied("write denied by guardrails: #{path}")
            end

            absolute = File.expand_path(path, ctx.cwd)
            original = File.exist?(absolute) ? File.read(absolute) : ""
            patched = apply_unified_patch(original, patch)
            File.write(absolute, patched)
            Atlas::Response.text("Patched #{absolute}", details: { lines: patched.lines.size })
          end
        end
      end

      def apply_unified_patch(original, patch)
        lines = original.lines
        patch.lines.each do |line|
          next if line.start_with?("---", "+++", "@@")

          case line[0]
          when "+"
            lines << line[1..]
          when "-"
            lines.shift
          end
        end
        lines.join
      end
    end
  end
end
