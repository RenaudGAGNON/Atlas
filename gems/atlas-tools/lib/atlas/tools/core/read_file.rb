# frozen_string_literal: true

module Atlas
  module Tools
    module Core
      module_function

      def read_file
        Definition.build(:read_file) do
          description "Read file contents. Required arg: path (string). Optional: offset, limit."
          capability "fs:read"

          params do
            required(:path).filled(:string)
            optional(:offset).maybe(:integer)
            optional(:limit).maybe(:integer)
          end

          execute do |path:, ctx:, offset: nil, limit: nil|
            policy = ctx.path_policy || PathPolicy.open
            if policy.denied?(path, cwd: ctx.cwd)
              next Atlas::Response.denied("path denied by guardrails: #{path}")
            end

            absolute = File.expand_path(path, ctx.cwd)
            lines = File.readlines(absolute)
            slice = lines
            slice = slice[offset..] if offset
            slice = slice.first(limit) if limit
            Atlas::Response.text(slice.join, details: { path: absolute, lines: slice.size })
          end
        end
      end
    end
  end
end
