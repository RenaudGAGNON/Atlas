# frozen_string_literal: true

require "yaml"

module Atlas
  module Context
    class SkillCatalog
      DEFAULT_DIRS = [
        -> { File.expand_path("~/.atlas/skills") },
        -> { File.join(Dir.pwd, ".atlas/skills") }
      ].freeze

      Skill = Data.define(:name, :description, :path)

      class << self
        attr_accessor :extra_roots
      end
      self.extra_roots = []

      def initialize(extra_roots: nil)
        @extra_roots = extra_roots.nil? ? Array(self.class.extra_roots) : Array(extra_roots)
      end

      def discover
        roots.flat_map { |dir| scan_dir(dir) }.uniq(&:name)
      end

      def load_body(name)
        skill = discover.find { |s| s.name == name.to_s }
        return nil unless skill

        content = File.read(skill.path)
        if content.start_with?("---")
          parts = content.split(/^---\s*$/, 3)
          parts.length >= 3 ? parts[2].strip : content
        else
          content
        end
      end

      def catalog_summary
        discover.map { |s| "- #{s.name}: #{s.description}" }.join("\n")
      end

      private

      def roots
        DEFAULT_DIRS.map(&:call) + @extra_roots
      end

      def scan_dir(root)
        return [] unless root && Dir.exist?(root)

        Dir.children(root).filter_map do |entry|
          path = File.join(root, entry, "SKILL.md")
          next unless File.file?(path)

          meta = parse_frontmatter(path)
          Skill.new(
            name: meta["name"] || entry,
            description: meta["description"] || "skill #{entry}",
            path: path
          )
        end
      end

      def parse_frontmatter(path)
        content = File.read(path)
        return {} unless content.start_with?("---")

        parts = content.split(/^---\s*$/, 3)
        return {} if parts.length < 3

        YAML.safe_load(parts[1], symbolize_names: false) || {}
      rescue StandardError
        {}
      end
    end
  end
end
