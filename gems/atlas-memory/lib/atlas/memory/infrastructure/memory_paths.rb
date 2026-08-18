# frozen_string_literal: true

module Atlas
  module Memory
    module MemoryPaths
      module_function

      def root
        base = ENV.fetch("ATLAS_HOME", File.expand_path("~/.atlas"))
        File.join(base, "memory")
      end

      def user_dir
        File.join(root, "user")
      end

      def global_dir
        File.join(root, "global")
      end

      def agent_dir(agent_id)
        File.join(root, "agents", agent_id.to_s)
      end

      def project_dir(slug)
        File.join(root, "projects", slug.to_s)
      end

      def conversation_dir(session_id)
        File.join(root, "conversations", session_id.to_s)
      end
    end
  end
end
