# frozen_string_literal: true

module Atlas
  module Memory
    class ProjectMemoryLayout
      include Atlas::Types::ResultMixin

      def initialize(root: nil)
        @root = root || MemoryPaths.root
      end

      def call(project_slug:, agent_id: nil, session_id: nil)
        dirs = [
          File.join(@root, "user"),
          File.join(@root, "global"),
          File.join(@root, "projects", project_slug.to_s)
        ]
        dirs << File.join(@root, "agents", agent_id.to_s) if agent_id
        dirs << File.join(@root, "conversations", session_id.to_s) if session_id

        dirs.each do |dir|
          FileUtils.mkdir_p(dir)
        end

        success(project_dir: File.join(@root, "projects", project_slug.to_s), created: dirs)
      rescue StandardError => e
        failure(e)
      end
    end
  end
end

require "fileutils"
