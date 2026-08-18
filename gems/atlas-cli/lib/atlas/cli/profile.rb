# frozen_string_literal: true

require "fileutils"

module Atlas
  module CLI
    module Profile
      module_function

      def name
        ENV.fetch("ATLAS_PROFILE", "default")
      end

      def root(profile = name)
        Pathname.new(File.expand_path("~/.atlas/profiles/#{profile}"))
      end

      def ensure!(profile = name)
        dir = root(profile)
        FileUtils.mkdir_p(dir.join("sessions"))
        FileUtils.mkdir_p(dir.join("memory"))
        dir
      end

      def config_path(profile = name)
        root(profile).join("config.yml")
      end
    end
  end
end
