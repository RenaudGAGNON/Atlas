# frozen_string_literal: true

module Atlas
  module Team
    class SoulLoader
      def initialize(config_root: nil)
        @config_root = config_root || default_config_root
      end

      def load(profile)
        return "" unless profile&.system_prompt_template

        path = File.join(@config_root, "config", profile.system_prompt_template)
        File.file?(path) ? File.read(path) : ""
      end

      private

      def default_config_root
        env = ENV.fetch("ATLAS_ROOT", nil)
        return File.expand_path(env) if env && !env.empty?

        candidate = File.expand_path("../../../../../..", __dir__)
        File.directory?(File.join(candidate, "config")) ? candidate : Dir.pwd
      end
    end
  end
end
