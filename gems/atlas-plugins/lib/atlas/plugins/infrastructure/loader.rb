# frozen_string_literal: true

require "yaml"

module Atlas
  module Plugins
    class Loader
      MANIFEST = "plugin.yaml"

      def initialize(paths: nil)
        @paths = paths || default_paths
      end

      def discover
        @paths.flat_map { |root| scan_root(root) }.uniq
      end

      def load_all!(enabled: nil)
        manifests = discover
        manifests = manifests.select { |m| enabled.include?(m[:name]) } if enabled
        manifests.each { |manifest| load_manifest!(manifest) }
        manifests
      end

      def load_manifest!(manifest)
        entrypoint = manifest[:entrypoint]
        path = File.join(manifest[:root], "lib", entrypoint)
        path = File.join(manifest[:root], entrypoint) unless File.file?(path)
        require path if File.file?(path)
        manifest
      end

      private

      def default_paths
        home = File.expand_path("~/.atlas/plugins")
        project = File.expand_path(".atlas/plugins", Dir.pwd)
        gems_root = File.expand_path("../../../../..", __dir__)
        bundled = Dir.glob(File.join(gems_root, "atlas-plugin-*"))
        [home, project] + bundled
      end

      def scan_root(root)
        return [] unless root && File.directory?(root)

        manifest_path = File.join(root, MANIFEST)
        return [parse_manifest(root, manifest_path)] if File.file?(manifest_path)

        Dir.children(root).filter_map do |name|
          dir = File.join(root, name)
          manifest_path = File.join(dir, MANIFEST)
          next unless File.file?(manifest_path)

          parse_manifest(dir, manifest_path)
        end
      end

      def parse_manifest(dir, path)
        data = YAML.safe_load_file(path, symbolize_names: true) || {}
        {
          name: data[:name],
          version: data[:version],
          entrypoint: data[:entrypoint],
          hooks: Array(data[:hooks]),
          tools: Array(data[:tools]),
          skills: Array(data[:skills]),
          mcp: Array(data[:mcp]),
          gateway: data[:gateway],
          capabilities: Array(data[:capabilities]).map(&:to_s),
          admin: data[:admin],
          root: dir
        }
      end
    end
  end
end
