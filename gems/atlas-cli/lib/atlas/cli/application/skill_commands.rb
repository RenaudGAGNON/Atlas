# frozen_string_literal: true

require "thor"
require "json"
require "yaml"
require "fileutils"

module Atlas
  module CLI
    module Commands
      class Skill < Thor
        package_name "atlas skill"

        desc "list", "List discovered skills + promoted registry"
        def list
          catalog = Atlas::Context::SkillCatalog.new.discover
          catalog.each { |s| puts "#{s.name}\t#{s.description}\t#{s.path}" }
          staging = Atlas::Supervisor::ToolStagingStore.new
          reg = staging.promoted_registry
          Array(reg["skills"]).each { |s| puts "promoted\t#{s['name']}\tv=#{s['version']}\t#{s['path']}" }
        end

        desc "stage PATH", "Stage a skill directory or SKILL.md"
        def stage(path)
          store = Atlas::Supervisor::ToolStagingStore.new
          item = store.stage_skill!(source_dir: path)
          puts JSON.pretty_generate(id: item.id, name: item.name, status: item.status, staging_path: item.staging_path)
        end

        desc "promote STAGING_ID", "Promote a validated staged skill"
        option :accept, type: :boolean, default: true
        def promote(staging_id)
          store = Atlas::Supervisor::ToolStagingStore.new
          item = store.find(staging_id)
          abort("not found") unless item
          abort("not a skill") unless item.kind == "skill"

          store.update!(item.id, validation: { accepted: options[:accept] })
          result = store.promote!(store.find(item.id))
          puts JSON.pretty_generate(result.merge(status: "promoted"))
        end

        desc "cards", "Show skill cards for promoted skills"
        def cards
          store = Atlas::Supervisor::ToolStagingStore.new
          Array(store.promoted_registry["skills"]).each do |skill|
            card = File.join(Dir.pwd, skill["path"].to_s, "skill.card.yml")
            if File.file?(card)
              puts YAML.dump(YAML.safe_load_file(card))
            else
              puts "#{skill['name']}: (no card)"
            end
          end
        end
      end
    end
  end
end
