# frozen_string_literal: true

require "thor"
require "json"
require "sequel"

module Atlas
  module CLI
    module Commands
      class Improve < Thor
        desc "metrics SESSION_ID", "Aggregate session metrics from runtime_events"
        option :profile, aliases: "-p", type: :string
        def metrics(session_id)
          db = connect_db
          store = Atlas::Runtime::SequelEventStore.new(db)
          eval_report = load_eval_report(session_id)
          result = Atlas::Runtime::SessionMetricsAggregator.new(event_store: store).call(
            session_id: session_id,
            eval_report: eval_report
          )
          abort(result.failure.message) if result.failure?

          puts JSON.pretty_generate(result.value!.to_h)
        end

        desc "analyze SESSION_ID", "Run ImprovementAdvisor and persist proposals"
        option :profile, aliases: "-p", type: :string
        def analyze(session_id)
          db = connect_db
          event_store = Atlas::Runtime::SequelEventStore.new(db)
          eval_report, failure_candidates = eval_context(session_id)
          metrics_result = Atlas::Runtime::SessionMetricsAggregator.new(event_store: event_store).call(
            session_id: session_id,
            eval_report: eval_report
          )
          abort(metrics_result.failure.message) if metrics_result.failure?

          proposals = Atlas::Supervisor::ImprovementProposalStore.new(db)
          advisor = build_advisor(store: proposals, db: db, event_store: event_store)
          result = advisor.call(
            metrics: metrics_result.value!,
            eval_report: eval_report,
            failure_candidates: failure_candidates
          )
          abort(result.failure.message) if result.failure?

          puts JSON.pretty_generate(result.value!)
        end

        desc "cluster SESSION_ID", "Mine failure patterns from session spans"
        option :profile, aliases: "-p", type: :string
        option :"bench-run", type: :string, desc: "Optional protocol run_id for benchmark failures"
        def cluster(session_id)
          db = connect_db
          event_store = Atlas::Runtime::SequelEventStore.new(db)
          bench_failures = bench_failures_for(options[:"bench-run"])
          clusterer = Atlas::Supervisor::FailureClusterer.new(
            event_store: event_store,
            llm_provider: llm_provider_if_enabled
          )
          result = clusterer.call(session_id: session_id, bench_failures: bench_failures)
          abort(result.failure.message) if result.failure?

          puts JSON.pretty_generate(result.value!)
        end

        desc "validate PROPOSAL_ID", "Benchmark-validate a proposal before apply"
        option :profile, aliases: "-p", type: :string
        option :"bench-run", type: :string, desc: "Protocol run_id (optional, for bench failure mining)"
        def validate(proposal_id)
          db = connect_db
          store = Atlas::Supervisor::ImprovementProposalStore.new(db)
          proposal = store.find(proposal_id)
          abort("proposal not found") unless proposal

          validation = if %w[tool.promote plugin.enable].include?(proposal[:kind].to_s)
                           validate_staging_proposal(proposal, db)
                         else
                           load_improvement_bridge.validate_proposal(proposal: proposal)
                         end
          updated = store.update_payload!(proposal_id, validation: validation)

          unless validation["accepted"] || validation[:accepted]
            store.update_status!(proposal_id, "rejected")
            abort("validation rejected: #{(validation['delta'] || validation[:checks]).to_json}")
          end

          puts JSON.pretty_generate(updated)
        end

        desc "list-staging", "List staged tools/plugins awaiting promotion"
        option :profile, aliases: "-p", type: :string
        option :status, type: :string, default: "pending", desc: "pending|validated|promoted|rejected"
        def list_staging
          staging = Atlas::Supervisor::ToolStagingStore.new
          rows = staging.list(status: options[:status])
          puts JSON.pretty_generate(rows.map(&:to_h))
        end

        desc "validate-staging STAGING_ID", "Run PromotionValidator on a staged item"
        option :profile, aliases: "-p", type: :string
        def validate_staging(staging_id)
          db = connect_db
          service = staging_service(db)
          result = service.validate_staging!(staging_id)
          abort(result.failure.message) if result.failure?

          puts JSON.pretty_generate(result.value!)
        end

        desc "list", "List improvement proposals"
        option :profile, aliases: "-p", type: :string
        option :status, type: :string, desc: "proposed|applied|rejected"
        def list
          db = connect_db
          rows = Atlas::Supervisor::ImprovementProposalStore.new(db).list(status: options[:status])
          puts JSON.pretty_generate(rows)
        end

        desc "show PROPOSAL_ID", "Show one proposal"
        option :profile, aliases: "-p", type: :string
        def show(proposal_id)
          db = connect_db
          row = Atlas::Supervisor::ImprovementProposalStore.new(db).find(proposal_id)
          abort("proposal not found") unless row

          puts JSON.pretty_generate(row)
        end

        desc "apply PROPOSAL_ID", "Apply an allowlisted proposal"
        option :profile, aliases: "-p", type: :string
        option :"skip-adversary", type: :boolean, default: false, desc: "Skip adversary gate even if enabled"
        def apply(proposal_id)
          db = connect_db
          store = Atlas::Supervisor::ImprovementProposalStore.new(db)
          proposal = store.find(proposal_id)
          abort("proposal not found") unless proposal

          unless proposal.dig(:payload, :validation)
            warn "No validation on proposal — run `atlas improve validate #{proposal_id}` first"
          end

          unless options[:"skip-adversary"]
            gate = Atlas::Supervisor::AdversaryGate.new(llm_provider: llm_provider_if_enabled)
            gate_result = gate.call(proposal: proposal, validation: { validation: proposal.dig(:payload, :validation) })
            abort(gate_result.failure.message) if gate_result.failure?
          end

          applier = Atlas::Supervisor::ApplyProposal.new(
            store: store,
            config_root: Dir.pwd,
            failure_pipeline: failure_pipeline(db),
            staging_store: Atlas::Supervisor::ToolStagingStore.new(config_root: Dir.pwd)
          )
          result = applier.call(proposal_id: proposal_id)
          abort(result.failure.message) if result.failure?

          puts JSON.pretty_generate(result.value!)
        end

        desc "reject PROPOSAL_ID", "Reject a proposal"
        option :profile, aliases: "-p", type: :string
        def reject(proposal_id)
          db = connect_db
          store = Atlas::Supervisor::ImprovementProposalStore.new(db)
          result = Atlas::Supervisor::ApplyProposal.new(store: store).reject(proposal_id: proposal_id)
          abort(result.failure.message) if result.failure?

          puts JSON.pretty_generate(result.value!)
        end

        private

        def connect_db
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          unless db.table_exists?(:runtime_events)
            abort("runtime_events table missing — run with DATABASE_URL or migrate")
          end

          Atlas::Supervisor::ImprovementProposalStore.new(db)
          db
        end

        def build_advisor(store:, db:, event_store:)
          Atlas::Supervisor::CompositeImprovementAdvisor.new(
            store: store,
            event_store: event_store,
            llm_provider: llm_provider_if_enabled
          )
        end

        def eval_context(session_id)
          report = load_eval_report(session_id)
          candidates = report.respond_to?(:failure_candidates) ? report.failure_candidates : []
          [report, candidates]
        end

        def load_eval_report(session_id)
          Atlas::Supervisor::SessionEvalLoader.load(session_id: session_id)
        end

        def failure_pipeline(db)
          memory_store = Atlas::Supervisor::MemoryContextWiring.memory_store(db)
          Atlas::Memory::FailureMemoryPipeline.new(db: db, memory_store: memory_store)
        end

        def llm_provider_if_enabled
          return nil unless ENV["ATLAS_IMPROVE_LLM"] == "1"
          return nil unless Atlas::Runtime::ProviderFactory.llm_configured?

          Atlas::Runtime::ProviderFactory.build
        rescue StandardError
          nil
        end

        def load_improvement_bridge
          path = File.expand_path("../../../../benchmarks/agent_harness/lib/improvement_bridge.rb", __dir__)
          require path if File.file?(path)
          AtlasAgentHarness::ImprovementBridge.new
        end

        def bench_failures_for(run_id)
          return nil if run_id.to_s.empty?

          load_improvement_bridge.load_bench_failures(run_id: run_id)
        end

        def staging_service(db)
          Atlas::Supervisor::StagingPromotionService.new(
            config_root: Dir.pwd,
            db: db,
            improvement_bridge: load_improvement_bridge
          )
        end

        def validate_staging_proposal(proposal, db)
          staging_id = proposal.dig(:payload, :staging_id)
          service = staging_service(db)
          result = service.validate_staging!(staging_id)
          abort(result.failure.message) if result.failure?

          result.value![:validation]
        end
      end
    end
  end
end
