# frozen_string_literal: true

module Atlas
  module Supervisor
    module MemoryContextWiring
      module_function

      def memory_store(db)
        Atlas::Memory::MemoryProviderFactory.build(db)
      end

      def context_builder(
        memory_store:, blackboard_store: nil, mission: nil, db: nil, system_prompt: nil, llm_provider: nil,
        promoted_catalog: nil
      )
        scope = project_scope(mission)
        project_id = scope.split(":", 2).last

        recall = lambda do |query:, limit:|
          if memory_store.is_a?(Atlas::Memory::HindsightAdapter)
            memory_store.recall(query: { text: query, scope: scope, limit: limit })
          else
            memory_store.recall(query: query, scope: scope, limit: limit)
          end
        end

        decisions_repo = db ? Atlas::Memory::DecisionsRepository.new(db) : nil

        blackboard = lambda do
          return {} unless blackboard_store && mission

          blackboard_store.snapshot(mission_id: mission.id)
        end

        mission_summary = lambda do
          mission&.objective.to_s
        end

        decisions_recall = lambda do |query:, limit:|
          return [] unless decisions_repo

          decisions_repo.search(project_id: project_id, query: query, limit: limit)
        end

        catalog = promoted_catalog || PromotedToolsCatalog.new
        Atlas::Context::BuildContext.new(
          recall_memory: recall,
          decisions_recall: decisions_recall,
          blackboard_snapshot: blackboard,
          mission_summary: mission_summary,
          system_prompt: system_prompt,
          summarizer: slot_summarizer(llm_provider: llm_provider),
          promoted_catalog: catalog
        )
      end

      def slot_summarizer(llm_provider: nil)
        return nil unless llm_provider
        return nil unless Atlas::Context::LlmSlotSummarizer.enabled?

        model = summarize_model
        Atlas::Context::LlmSlotSummarizer.new(
          complete: lambda { |messages:, model:|
            llm_provider.complete(messages: messages, model: model)
          },
          model: model
        )
      end

      def summarize_model
        spec = Atlas::Router::ResolveModel.new.call(task: { task_type: "summarize" })
        spec.success? ? spec.value!.model : "openai/gpt-4o-mini"
      end

      def project_scope(mission)
        slug = mission&.workflow_id || mission&.team_id || "default"
        "project:#{slug}"
      end

      def ensure_project_layout!(mission, session_id: nil)
        slug = mission.workflow_id || mission.team_id || "agentai"
        Atlas::Memory::ProjectMemoryLayout.new.call(
          project_slug: slug,
          session_id: session_id
        )
      end
    end
  end
end
