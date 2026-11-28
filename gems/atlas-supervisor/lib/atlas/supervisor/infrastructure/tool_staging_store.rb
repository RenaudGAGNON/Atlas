# frozen_string_literal: true

require "json"
require "fileutils"
require "securerandom"
require "time"
require "yaml"
require "pathname"

module Atlas
  module Supervisor
    # Manages staged tools/plugins before promotion to production paths.
    class ToolStagingStore
      STATUSES = %w[pending validated promoted rejected].freeze

      StagedItem = Data.define(
        :id,
        :kind,
        :name,
        :source_path,
        :staging_path,
        :status,
        :created_at,
        :validation,
        :proposal_id
      )

      def initialize(config_root: Dir.pwd)
        @config_root = config_root
        @staging_root = File.join(config_root, ".atlas/staging")
        @registry_path = File.join(@staging_root, "registry.json")
        @promoted_path = File.join(config_root, ".atlas/promoted/registry.yml")
        ensure_layout!
      end

      def stage_tool!(source_path:, content: nil)
        name = File.basename(source_path.to_s, ".rb")
        dir = File.join(@staging_root, "tools", name)
        FileUtils.mkdir_p(dir)
        staging_file = File.join(dir, "tool.rb")
        if content
          File.write(staging_file, content)
        elsif File.file?(expand(source_path))
          FileUtils.cp(expand(source_path), staging_file)
        end

        upsert_item(
          kind: "tool",
          name: name,
          source_path: source_path.to_s,
          staging_path: relative(staging_file),
          status: "pending"
        )
      end

      def stage_plugin!(source_dir:, name: nil)
        src = expand(source_dir)
        plugin_name = name || File.basename(src)
        dest = File.join(@staging_root, "plugins", plugin_name)
        FileUtils.mkdir_p(File.dirname(dest))
        FileUtils.rm_rf(dest) if File.directory?(dest)
        FileUtils.cp_r(src, dest)

        upsert_item(
          kind: "plugin",
          name: plugin_name,
          source_path: relative(src),
          staging_path: relative(dest),
          status: "pending"
        )
      end

      def stage_skill!(source_dir:, name: nil)
        src = expand(source_dir)
        skill_name = name || File.basename(src)
        dest = File.join(@staging_root, "skills", skill_name)
        FileUtils.mkdir_p(File.dirname(dest))
        FileUtils.rm_rf(dest) if File.directory?(dest)
        FileUtils.cp_r(src, dest) if File.directory?(src)
        skill_md = File.join(src, "SKILL.md")
        if File.file?(src)
          FileUtils.mkdir_p(dest)
          FileUtils.cp(src, File.join(dest, "SKILL.md"))
        elsif File.file?(skill_md)
          FileUtils.mkdir_p(dest) unless File.directory?(dest)
        end

        card_src = File.join(dest, "skill.card.yml")
        unless File.file?(card_src)
          File.write(card_src, YAML.dump({
                                           "name" => skill_name,
                                           "summary" => skill_name,
                                           "source" => "local",
                                           "version" => "0.1.0",
                                           "trust" => "community",
                                           "capabilities" => ["memory:read"]
                                         }))
        end

        upsert_item(
          kind: "skill",
          name: skill_name,
          source_path: relative(src),
          staging_path: relative(dest),
          status: "pending"
        )
      end

      def list(status: nil)
        registry[:items].filter_map do |row|
          next if status && row[:status].to_s != status.to_s

          hydrate(row)
        end
      end

      def find(id)
        row = registry[:items].find { |item| item[:id].to_s == id.to_s }
        row && hydrate(row)
      end

      def find_by_name(name, kind: nil)
        row = registry[:items].find do |item|
          item[:name].to_s == name.to_s && (kind.nil? || item[:kind].to_s == kind.to_s)
        end
        row && hydrate(row)
      end

      def update!(id, attrs)
        items = registry[:items]
        idx = items.index { |item| item[:id].to_s == id.to_s }
        raise Atlas::Types::ValidationError, "staging item not found" unless idx

        items[idx] = items[idx].merge(attrs.transform_keys(&:to_sym))
        save_registry!
        find(id)
      end

      def promote!(item)
        case item.kind
        when "tool" then promote_tool!(item)
        when "plugin" then promote_plugin!(item)
        when "skill" then promote_skill!(item)
        else
          raise Atlas::Types::ValidationError, "unknown staging kind #{item.kind}"
        end
      end

      def promoted_registry
        path = @promoted_path
        return { "tools" => [], "plugins" => [], "skills" => [] } unless File.file?(path)

        require "yaml"
        data = YAML.safe_load_file(path) || {}
        data["tools"] ||= []
        data["plugins"] ||= []
        data["skills"] ||= []
        data
      end

      private

      def ensure_layout!
        FileUtils.mkdir_p(File.join(@staging_root, "tools"))
        FileUtils.mkdir_p(File.join(@staging_root, "plugins"))
        FileUtils.mkdir_p(File.join(@staging_root, "skills"))
        FileUtils.mkdir_p(File.dirname(@promoted_path))
        save_registry! unless File.file?(@registry_path)
      end

      def registry
        @registry ||= if File.file?(@registry_path)
                        JSON.parse(File.read(@registry_path), symbolize_names: true)
                      else
                        { items: [] }
                      end
      end

      def save_registry!
        File.write(@registry_path, JSON.pretty_generate(registry))
      end

      def upsert_item(kind:, name:, source_path:, staging_path:, status:)
        existing = registry[:items].find { |i| i[:kind].to_s == kind.to_s && i[:name].to_s == name.to_s }
        if existing
          update!(existing[:id], source_path: source_path, staging_path: staging_path, status: status)
          return find(existing[:id])
        end

        id = SecureRandom.uuid
        row = {
          id: id,
          kind: kind.to_s,
          name: name.to_s,
          source_path: source_path,
          staging_path: staging_path,
          status: status,
          created_at: Time.now.utc.iso8601,
          validation: nil,
          proposal_id: nil
        }
        registry[:items] << row
        save_registry!
        hydrate(row)
      end

      def hydrate(row)
        StagedItem.new(
          id: row[:id],
          kind: row[:kind].to_s,
          name: row[:name].to_s,
          source_path: row[:source_path].to_s,
          staging_path: row[:staging_path].to_s,
          status: row[:status].to_s,
          created_at: row[:created_at],
          validation: row[:validation],
          proposal_id: row[:proposal_id]
        )
      end

      def promote_tool!(item)
        src = expand(item.staging_path)
        target = expand(item.source_path)
        target = File.join(@config_root, "tools", "#{item.name}.rb") unless target.end_with?(".rb")

        FileUtils.mkdir_p(File.dirname(target))
        FileUtils.cp(src, target)

        reg = promoted_registry
        reg["tools"] = Array(reg["tools"]).reject { |t| t["name"] == item.name }
        reg["tools"] << {
          "name" => item.name,
          "path" => relative(target),
          "promoted_at" => Time.now.utc.iso8601
        }
        write_promoted!(reg)
        update!(item.id, status: "promoted")
        { target: target, registry: reg }
      end

      def promote_plugin!(item)
        src = expand(item.staging_path)
        target = File.join(@config_root, ".atlas/plugins", item.name)
        FileUtils.mkdir_p(File.dirname(target))
        FileUtils.rm_rf(target) if File.directory?(target)
        FileUtils.cp_r(src, target)

        reg = promoted_registry
        reg["plugins"] = Array(reg["plugins"]).reject { |p| p["name"] == item.name }
        reg["plugins"] << {
          "name" => item.name,
          "path" => relative(target),
          "promoted_at" => Time.now.utc.iso8601
        }
        write_promoted!(reg)
        update!(item.id, status: "promoted")
        { target: target, registry: reg }
      end

      def promote_skill!(item)
        src = expand(item.staging_path)
        target = File.join(@config_root, ".atlas/skills", item.name)
        FileUtils.mkdir_p(File.dirname(target))
        FileUtils.rm_rf(target) if File.directory?(target)
        FileUtils.cp_r(src, target)

        history = File.join(@config_root, ".atlas/skills/applied_history.jsonl")
        FileUtils.mkdir_p(File.dirname(history))
        File.open(history, "a") do |f|
          f.puts(JSON.generate(name: item.name, promoted_at: Time.now.utc.iso8601, path: relative(target)))
        end

        reg = promoted_registry
        reg["skills"] = Array(reg["skills"]).reject { |s| s["name"] == item.name }
        card_path = File.join(target, "skill.card.yml")
        card = File.file?(card_path) ? (YAML.safe_load_file(card_path) || {}) : {}
        reg["skills"] << {
          "name" => item.name,
          "path" => relative(target),
          "version" => card["version"] || "0.1.0",
          "trust" => card["trust"] || "community",
          "promoted_at" => Time.now.utc.iso8601
        }
        write_promoted!(reg)
        update!(item.id, status: "promoted")
        { target: target, registry: reg }
      end

      def write_promoted!(data)
        require "yaml"
        File.write(@promoted_path, YAML.dump(data))
      end

      def expand(path)
        path = path.to_s
        return path if path.start_with?("/")

        File.expand_path(path, @config_root)
      end

      def relative(path)
        Pathname.new(expand(path)).relative_path_from(Pathname.new(@config_root)).to_s
      rescue ArgumentError
        path.to_s
      end
    end
  end
end

require "pathname"
