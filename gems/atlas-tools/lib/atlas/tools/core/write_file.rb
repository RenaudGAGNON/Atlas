# frozen_string_literal: true

require "fileutils"

module Atlas
  module Tools
    module Core
      module_function

      def write_file
        Definition.build(:write_file) do
          description "Write content to a file"
          capability "fs:write"

          params do
            required(:path).filled(:string)
            required(:content).filled(:string)
          end

          execute do |path:, content:, ctx:|
            absolute = File.expand_path(path, ctx.cwd)
            if absolute.start_with?(ctx.cwd)
              FileUtils.mkdir_p(File.dirname(absolute))
              File.write(absolute, content)
              Atlas::Response.text("Wrote #{absolute}", details: { bytes: content.bytesize })
            else
              Atlas::Response.denied("write outside cwd requires approval")
            end
          end
        end
      end
    end
  end
end
