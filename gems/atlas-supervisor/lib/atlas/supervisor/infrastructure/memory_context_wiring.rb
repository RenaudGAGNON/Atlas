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
        promoted_catalog: nil, agent_id: nil, agent: nil,
        workspace_id: nil, user_id: nil, workspace_store: nil, session_id: nil
      )
        resolved_agent = resolve_agent(agent_id: agent_id, agent: agent, mission: mission)
        store = workspace_store || default_workspace_store(db)
        scopes = recall_scopes_for(
          mission: mission,
          agent_id: resolved_agent&.memory_scope || agent_id,
          cross_conversation: resolved_agent.nil? ? true : resolved_agent.cross_conversation?,
          workspace_id: workspace_id,
          user_id: user_id,
          workspace_store: store,
          session_id: session_id
        )
        multi = Atlas::Memory::MultiScopeRecall.new(store: memory_store)
        workspace_bound = scopes_from_workspace?(
          workspace_id: workspace_id, user_id: user_id, workspace_store: store, session_id: session_id
        )

        recall = lambda do |query:, limit:|
          if memory_store.is_a?(Atlas::Memory::HindsightAdapter)
            scope = project_scope(mission)
            memory_store.recall(query: { text: query, scope: scope, limit: limit })
          elsif resolved_agent && !resolved_agent.cross_conversation? && !workspace_bound
            memory_store.recall(query: query, scope: project_scope(mission), limit: limit)
          else
            live_scopes = recall_scopes_for(
              mission: mission,
              agent_id: resolved_agent&.memory_scope || agent_id,
              cross_conversation: resolved_agent.nil? ? true : resolved_agent.cross_conversation?,
              workspace_id: workspace_id,
              user_id: user_id,
              workspace_store: store,
              session_id: session_id || Thread.current[:atlas_session_id]
            )
            result = multi.call(query: query, scopes_with_weights: live_scopes, limit: limit, gate_auto: true)
            result.success? ? result.value! : []
          end
        end

        decisions_repo = db ? Atlas::Memory::DecisionsRepository.new(db) : nil
        project_id = project_scope(mission).split(":", 2).last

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

      def recall_scopes_for(
        mission:, agent_id: nil, cross_conversation: true,
        workspace_id: nil, user_id: nil, workspace_store: nil, session_id: nil
      )
        wid, uid = resolve_workspace_identity(
          workspace_id: workspace_id, user_id: user_id, workspace_store: workspace_store, session_id: session_id
        )
        if wid && uid && workspace_store.respond_to?(:memory_scopes_for)
          acl = Array(workspace_store.memory_scopes_for(workspace_id: wid, user_id: uid))
          return acl if acl.any?
        end

        project = project_scope(mission)
        return [[project, 1.0]] unless cross_conversation

        agent = agent_scope(mission: mission, agent_id: agent_id)
        [
          [agent, 0.20],
          [project, 0.55],
          ["global:org", 0.25]
        ]
      end

      def resolve_workspace_identity(workspace_id:, user_id:, workspace_store:, session_id:)
        wid = (workspace_id || ENV["ATLAS_WORKSPACE_ID"]).to_s
        uid = (user_id || ENV["ATLAS_WORKSPACE_USER"]).to_s
        sid = (session_id || ENV["ATLAS_SESSION_ID"] || Thread.current[:atlas_session_id]).to_s

        if wid.empty? && workspace_store.respond_to?(:find_by_session) && !sid.empty?
          ws = workspace_store.find_by_session(sid)
          if ws
            wid = ws[:id].to_s
            uid = uid.empty? ? (ws[:members].find { |m| m.role == "owner" }&.user_id).to_s : uid
          end
        end

        [wid.empty? ? nil : wid, uid.empty? ? nil : uid]
      end

      def scopes_from_workspace?(workspace_id:, user_id:, workspace_store:, session_id:)
        wid, uid = resolve_workspace_identity(
          workspace_id: workspace_id, user_id: user_id, workspace_store: workspace_store, session_id: session_id
        )
        return false unless wid && uid && workspace_store.respond_to?(:memory_scopes_for)

        Array(workspace_store.memory_scopes_for(workspace_id: wid, user_id: uid)).any?
      end

      def default_workspace_store(db)
        return nil unless db && defined?(Atlas::Runtime::SharedWorkspaceStore)

        Atlas::Runtime::SharedWorkspaceStore.new(db: db)
      rescue StandardError
        nil
      end

      def resolve_agent(agent_id:, agent:, mission:)
        return agent if agent.respond_to?(:cross_conversation?)
        return nil unless defined?(Atlas::Team::AgentRegistry)

        id = agent_id.to_s
        id = mission&.team_id.to_s if id.empty?
        return nil if id.empty?

        found = Atlas::Team::AgentRegistry.new.find(id.include?(":") ? id.split(":", 2).last : id)
        found.success? ? found.value! : nil
      rescue StandardError
        nil
      end

      def agent_scope(mission:, agent_id: nil)
        return agent_id.to_s if agent_id.to_s.include?(":")
        return "agent:#{agent_id}" if agent_id && !agent_id.to_s.empty?

        team = mission&.team_id.to_s
        team.empty? ? "agent:default" : "agent:#{team}"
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

      def schedule_post_mission_memory!(mission:, memory_store:)
        project_id = project_scope(mission).split(":", 2).last
        Atlas::Memory::ReflectJob.new(provider: memory_store).schedule_reflect(project_id: project_id)

        fts = unwrap_fts(memory_store)
        purge = lambda do |id|
          next unless memory_store.respond_to?(:purge_vector)

          memory_store.purge_vector(id, scope: project_scope(mission))
        end
        Atlas::Memory::RetentionJob.new(store: fts || memory_store, qdrant_purge: purge).prune!(dry_run: false)
      rescue StandardError
        nil
      end

      def unwrap_fts(store)
        return store if store.is_a?(Atlas::Memory::SequelMemoryStore)
        return store.instance_variable_get(:@fts_store) if store.respond_to?(:instance_variable_get)

        store
      end
    end
  end
end
