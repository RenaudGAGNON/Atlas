# frozen_string_literal: true

require "thor"
require "json"

module Atlas
  module CLI
    module Commands
      class Graph < Thor
        package_name "atlas graph"

        def self.exit_on_failure?
          true
        end

        desc "sync", "Sync PG decisions to Neo4j graph"
        option :project, type: :string, required: true, aliases: "-P", desc: "Project ID"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        def sync
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          repo = Atlas::Memory::DecisionsRepository.new(db)
          graph = Atlas::Memory::DecisionGraphFactory.build
          result = Atlas::Memory::SyncDecisionsToGraph.new(decisions_repo: repo, graph_store: graph).call(
            project_id: options[:project]
          )
          abort(result.failure.message) if result.failure?

          report = result.value!
          puts JSON.generate(
            project_id: report.project_id,
            synced: report.synced,
            skipped: report.skipped,
            graph_available: report.graph_available
          )
        end

        desc "query QUERY", "Query decision rationale (Neo4j or PG fallback)"
        option :project, type: :string, required: true, aliases: "-P", desc: "Project ID"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        def query(query_string)
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          repo = Atlas::Memory::DecisionsRepository.new(db)
          graph = Atlas::Memory::DecisionGraphFactory.build
          result = Atlas::Memory::QueryDecisionsGraph.new(graph_store: graph, decisions_repo: repo).call(
            project_id: options[:project],
            query: query_string
          )
          abort(result.failure.message) if result.failure?

          puts JSON.generate(result.value!)
        end

        desc "viz", "Write a self-contained HTML visualization of the decision graph"
        option :project, type: :string, required: true, aliases: "-P", desc: "Project ID"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        option :output, aliases: "-o", type: :string, desc: "Output HTML path"
        option :open, type: :boolean, default: false, desc: "Print the HTML path only (does not launch a browser)"
        def viz
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          repo = Atlas::Memory::DecisionsRepository.new(db)
          graph = Atlas::Memory::DecisionGraphFactory.build
          result = Atlas::Memory::ExportDecisionGraph.new(graph_store: graph, decisions_repo: repo).call(
            project_id: options[:project]
          )
          abort(result.failure.message) if result.failure?

          snapshot = result.value!
          html = Atlas::Memory::RenderDecisionGraphHtml.new.call(
            project_id: options[:project],
            nodes: snapshot[:nodes],
            edges: snapshot[:edges],
            source: snapshot[:source]
          )
          path = viz_output_path(profile)
          File.write(path, html)
          puts path
        end

        private

        def viz_output_path(profile)
          explicit = options[:output].to_s
          return File.expand_path(explicit) unless explicit.empty?

          Profile.ensure!(profile)
          Profile.root(profile).join("graph-#{options[:project]}.html").to_s
        end
      end
    end
  end
end
