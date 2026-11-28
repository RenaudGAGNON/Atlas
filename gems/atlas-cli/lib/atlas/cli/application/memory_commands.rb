# frozen_string_literal: true

require "thor"
require "json"

module Atlas
  module CLI
    module Commands
      class Memory < Thor
        package_name "atlas memory"

        desc "stats", "Memory counts by status/scope"
        option :profile, aliases: "-p", type: :string
        option :json, type: :boolean, default: false
        def stats
          store = memory_store
          payload = store.respond_to?(:stats) ? store.stats : { total: 0 }
          if options[:json]
            puts JSON.pretty_generate(payload)
          else
            puts "total=#{payload[:total]} avg_access=#{payload[:avg_access_count].to_f.round(2)}"
            (payload[:by_status] || {}).each do |status, scopes|
              scopes.each do |scope, count|
                puts "  #{status}/#{scope}: #{count}"
              end
            end
          end
        end

        desc "prune", "Expire cold memories (TTL / decay policy)"
        option :profile, aliases: "-p", type: :string
        option :dry_run, type: :boolean, default: true
        option :json, type: :boolean, default: false
        def prune
          store = memory_store
          fts = unwrap_fts(store)
          result = Atlas::Memory::RetentionJob.new(store: fts).prune!(dry_run: options[:dry_run])
          if options[:json]
            puts JSON.pretty_generate(result)
          else
            mode = result[:dry_run] ? "dry-run" : "applied"
            puts "memory prune #{mode}: #{result[:pruned_count]} candidates"
            result[:candidates].first(20).each do |c|
              puts "  #{c[:id]} #{c[:scope]} access=#{c[:access_count]}"
            end
          end
        end

        desc "recall QUERY", "Recall memories (multi-scope)"
        option :profile, aliases: "-p", type: :string
        option :project, type: :string, default: "default"
        option :agent, type: :string, default: "default"
        option :limit, type: :numeric, default: 10
        option :explain, type: :boolean, default: false
        def recall(query)
          store = memory_store
          scopes = [
            ["agent:#{options[:agent]}", 0.20],
            ["project:#{options[:project]}", 0.55],
            ["global:org", 0.25]
          ]
          result = Atlas::Memory::MultiScopeRecall.new(store: store).call(
            query: query,
            scopes_with_weights: scopes,
            limit: options[:limit],
            gate_auto: true
          )
          abort(result.failure.message) if result.failure?

          result.value!.each do |hit|
            line = "- #{hit[:id]} [#{hit[:recall_scope] || hit[:scope]}] #{hit[:content].to_s[0, 120]}"
            if options[:explain]
              reason = Atlas::Memory::Provenance.exclusion_reason(hit)
              line += " score=#{hit[:retention_score].to_f.round(3)} status=#{hit[:status]} trust=#{trust_of(hit)}"
              line += " excluded=#{reason}" if reason
            end
            puts line
          end
        end

        desc "wiki SCOPE_ID", "Project or read memory wiki pages"
        option :profile, aliases: "-p", type: :string
        option :scope, type: :string, default: "project"
        option :write, type: :boolean, default: true
        def wiki(scope_id)
          store = unwrap_fts(memory_store)
          wiki = Atlas::Memory::ProjectMemoryWiki.new(store: store)
          if options[:write]
            result = wiki.call(scope: options[:scope], scope_id: scope_id)
          else
            result = wiki.read(scope: options[:scope], scope_id: scope_id)
          end
          abort(result.failure.message) if result.failure?
          puts JSON.pretty_generate(result.value!)
        end

        private

        def memory_store
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          Atlas::Memory::MemoryProviderFactory.build(db)
        end

        def unwrap_fts(store)
          return store if store.is_a?(Atlas::Memory::SequelMemoryStore)

          store.instance_variable_get(:@fts_store) || store
        end

        def trust_of(hit)
          provenance = hit[:provenance] || hit["provenance"] || {}
          provenance = provenance.transform_keys(&:to_s) if provenance.is_a?(Hash)
          provenance.is_a?(Hash) ? provenance["trust"] : nil
        end
      end
    end
  end
end
