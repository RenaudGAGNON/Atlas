# frozen_string_literal: true

require "fileutils"

module Atlas
  module Tools
    module Core
      module_function

      def write_file
        Definition.build(:write_file) do
          description "Write content to a file. Required args: path (string), content (string)."
          capability "fs:write"

          params do
            required(:path).filled(:string)
            required(:content).filled(:string)
          end

          execute do |path:, content:, ctx:|
            policy = ctx.path_policy || PathPolicy.open
            unless policy.writable?(path, cwd: ctx.cwd)
              next Atlas::Response.denied("write denied by guardrails: #{path}")
            end

            absolute = File.expand_path(path, ctx.cwd)
            FileUtils.mkdir_p(File.dirname(absolute))
            File.write(absolute, content)
            Atlas::Response.text("Wrote #{absolute}", details: { bytes: content.bytesize })
          end
        end
      end
    end
  end
end
