# frozen_string_literal: true

require "securerandom"

module Atlas
  module Gateway
    class HandleMessage
      include Atlas::Types::ResultMixin

      def initialize(
        adapter:,
        pairing_policy:,
        session_registry:,
        run_turn:,
        tool_registry:,
        renderer: DiscordRenderer.new,
        memory_store: nil,
        org_resolver: nil,
        team_registry: nil,
        agent_registry: nil,
        role_tools: nil,
        delegation_bus: nil,
        conversation_store: nil,
        surface: :discord,
        config_root: nil,
        model_resolver: nil,
        turn_gate: nil,
        model_router: nil
      )
        @adapter = adapter
        @pairing_policy = pairing_policy
        @session_registry = session_registry
        @run_turn = run_turn
        @tool_registry = tool_registry
        @renderer = renderer
        @memory_store = memory_store
        @org_resolver = org_resolver
        @team_registry = team_registry
        @agent_registry = agent_registry
        @role_tools = role_tools
        @delegation_bus = delegation_bus
        @conversation_store = conversation_store
        @surface = surface.to_sym
        @config_root = config_root || Dir.pwd
        @model_resolver = model_resolver || Atlas::Runtime::ModelResolver.new(config_root: @config_root)
        @turn_gate = turn_gate
        @model_router = model_router
      end

      def call(user_id:, channel_id:, content:, message_id: nil, thread_id: nil, in_thread: false, is_dm: false, parent_channel_id: nil)
        unless @pairing_policy.authorized?(user_id: user_id, channel_id: channel_id, surface: :gateway)
          return pairing_flow(user_id: user_id, channel_id: channel_id, content: content, message_id: message_id)
        end

        gated = apply_turn_gate(content: content, channel_id: channel_id, message_id: message_id)
        return gated if gated

        owner = @org_resolver ? @org_resolver.resolve(user_id: user_id, channel_id: channel_id) : @session_registry.owner_for(user_id: user_id)
        thread, conversation, session_id = resolve_thread_and_conversation(
          user_id: user_id,
          channel_id: channel_id,
          thread_id: thread_id,
          team: owner[:team],
          role: owner[:role]
        )
        role, team = bind_role_and_team(user_id: user_id, thread: thread, owner: owner)
        owner = owner.merge(role: role, team: team)
        agent = bind_agent_context!(owner)
        registry = registry_for(owner, agent: agent)
        persist_user_message(thread, content, message_id)

        delivery_channel_id = ensure_discord_thread!(
          channel_id: channel_id,
          message_id: message_id,
          content: content,
          in_thread: in_thread,
          is_dm: is_dm,
          thread: thread
        )
        # Once we moved the Atlas conversation onto the Discord thread id, later
        # user messages in that thread resolve the same conversation via channel_id.
        thread = @conversation_store.get_thread(thread[:id]) if @conversation_store && thread

        stream_id = SecureRandom.uuid
        resolved_model = resolve_turn_model(
          user_id: user_id,
          thread: thread,
          agent: agent,
          content: content,
          role: role
        )

        result = Atlas::Runtime::SpanContext.with_child(
          kind: "session",
          session_id: session_id,
          team: team,
          role: role
        ) do
          ctx = execution_context(session_id, owner, agent: agent)
          isolation = Thread.current[:atlas_isolation]
          cap = capability_context_for(registry, ctx, role: role)
          registry.with_capability_context(cap) do
            registry.with_context(ctx) do
              begin_assistant_stream(delivery_channel_id, stream_id, thread, isolation: isolation)
              turn_result = @run_turn.call(
                user_id: user_id,
                session_id: session_id,
                user_message: compose_message(content, owner),
                conversation: conversation,
                tools: registry.llm_tools,
                system_role: role,
                team: team,
                model: resolved_model.model,
                llm_provider: resolved_model.provider,
                on_delta: stream_delta_handler(delivery_channel_id, stream_id, thread, isolation: isolation)
              )
              apply_owner_handoff(user_id)
              deliver_turn(
                turn_result,
                delivery_channel_id,
                message_id,
                user_id,
                thread,
                content,
                stream_id: stream_id,
                user_persisted: true,
                isolation: isolation
              )
            end
          end
        end
        result
      rescue StandardError => e
        deliver_reply(channel_id, message_id, "Error: #{e.message}")
        failure(e)
      end

      private

      def apply_turn_gate(content:, channel_id:, message_id:)
        return nil unless @turn_gate

        result = @turn_gate.call(user_message: content, surface: @surface)
        if result.failure?
          warn "[atlas-gateway] turn gate failed: #{result.failure} — continuing to RunTurn"
          return nil
        end

        verdict = result.value!
        warn "[atlas-gateway] turn gate action=#{verdict.action} reason=#{verdict.reason}"
        return nil if verdict.run?

        if verdict.stop?
          @adapter.reply(
            channel_id: channel_id,
            content: "Stopped.",
            reference_message_id: message_id
          )
          return success(:gated_stop)
        end

        # skip — do not burn a RunTurn (ambient / chitchat)
        success(:gated_skip)
      end

      def ensure_discord_thread!(channel_id:, message_id:, content:, in_thread:, is_dm:, thread:)
        return channel_id unless @surface == :discord
        return channel_id if in_thread || is_dm
        return channel_id if message_id.to_s.empty?
        return channel_id unless @adapter.respond_to?(:start_thread!)
        return channel_id if @adapter.respond_to?(:reply_in_threads?) && !@adapter.reply_in_threads?

        created = @adapter.start_thread!(
          channel_id: channel_id,
          message_id: message_id,
          name: content
        )
        discord_thread_id = created && created[:discord_thread_id].to_s
        return channel_id if discord_thread_id.nil? || discord_thread_id.empty?

        if @conversation_store && thread
          @conversation_store.update_thread!(thread[:id], channel_id: discord_thread_id)
        end
        discord_thread_id
      rescue StandardError => e
        warn "[atlas-gateway] could not open Discord thread: #{e.message}"
        channel_id
      end

      def live_chat?
        @adapter.respond_to?(:publish_chat_event)
      end

      def begin_assistant_stream(channel_id, stream_id, thread, isolation: nil)
        if live_chat?
          publish_live(channel_id, {
                         id: stream_id,
                         role: "assistant",
                         content: "",
                         streaming: true,
                         status: "thinking",
                         isolation: isolation,
                         thread_id: thread&.dig(:id),
                         at: Time.now.utc.iso8601
                       })
        else
          send_progress(channel_id, isolation_progress(isolation))
        end
      end

      def stream_delta_handler(channel_id, stream_id, thread, isolation: nil)
        return nil unless live_chat?

        accumulated = +""
        lambda do |delta|
          if content_snapshot?(delta)
            accumulated = snapshot_text(delta)
          else
            text = delta_text(delta)
            next if text.empty?

            accumulated << text
          end
          publish_live(channel_id, {
                         id: stream_id,
                         role: "assistant",
                         content: accumulated.dup,
                         streaming: true,
                         isolation: isolation,
                         thread_id: thread&.dig(:id),
                         at: Time.now.utc.iso8601
                       })
        end
      end

      def content_snapshot?(delta)
        delta.is_a?(Hash) && (delta[:type] == :content_snapshot || delta["type"] == "content_snapshot")
      end

      def snapshot_text(delta)
        (delta[:text] || delta["text"]).to_s
      end

      def delta_text(delta)
        return "" unless delta.is_a?(Hash)

        if delta[:type] == :content || delta["type"] == "content"
          return (delta[:text] || delta["text"]).to_s
        end

        piece = delta.dig("choices", 0, "delta") || delta.dig(:choices, 0, :delta) || {}
        (piece["content"] || piece[:content]).to_s
      end

      def publish_live(channel_id, event)
        @adapter.publish_chat_event(channel_id, event)
      end

      def resolve_thread_and_conversation(user_id:, channel_id:, thread_id:, team:, role:)
        if @conversation_store
          thread = thread_id && @conversation_store.get_thread(thread_id)
          thread ||= @conversation_store.find_or_create_thread!(
            surface: @surface,
            user_id: user_id,
            channel_id: channel_id,
            session_id: @session_registry.session_id_for(user_id: user_id),
            team: team,
            role: role
          )
          # Fill blanks only — never clobber an explicit thread binding (web agent picker).
          patch = {}
          patch[:team] = team if team.to_s != "" && thread[:team].to_s.empty?
          patch[:role] = role if role.to_s != "" && thread[:role].to_s.empty?
          if patch.any?
            thread = @conversation_store.update_thread!(thread[:id], **patch)
          end
          conversation = @conversation_store.load_conversation(thread[:id])
          [thread, conversation, thread[:session_id]]
        else
          session_id = @session_registry.session_id_for(user_id: user_id)
          [nil, nil, session_id]
        end
      end

      def bind_role_and_team(user_id:, thread:, owner:)
        role = thread&.dig(:role).to_s
        role = owner[:role].to_s if role.empty?
        role = "developer" if role.empty?
        team = thread&.dig(:team).to_s
        team = owner[:team].to_s if team.empty?
        team = nil if team.empty?
        @session_registry.set_owner!(
          user_id: user_id,
          team: team.to_s,
          role: role,
          agent_id: owner[:agent_id],
          memory_scope: owner[:memory_scope]
        )
        [role, team]
      end

      def bind_agent_context!(owner)
        agent = resolve_agent(owner)
        if agent
          Thread.current[:atlas_agent_id] = agent.id
          Thread.current[:atlas_agent_memory_scope] = agent.memory_scope
          Thread.current[:atlas_agent_soul] = @agent_registry.load_soul(agent)
        else
          Thread.current[:atlas_agent_id] = nil
          Thread.current[:atlas_agent_memory_scope] = default_memory_scope
          Thread.current[:atlas_agent_soul] = role_soul(owner[:role])
        end
        agent
      end

      def resolve_turn_model(user_id:, thread:, agent:, content: nil, role: nil)
        ref = thread&.dig(:model).to_s
        ref = agent.model.to_s if ref.empty? && agent&.model
        ref = @session_registry.model_for(user_id: user_id) if ref.empty?
        if ref.empty?
          ref = route_model_ref(content: content).to_s
        end
        @model_resolver.resolve(ref)
      end

      def route_model_ref(content:)
        router = model_router
        return nil unless router

        # Intentionally omit task_role so the decision classifier can choose.
        result = router.call(task: { objective: content.to_s })
        return nil unless result.success?

        result.value!.model
      rescue StandardError => e
        warn "[atlas-gateway] model router failed: #{e.message}"
        nil
      end

      def model_router
        return @model_router if @model_router
        return nil unless defined?(Atlas::Router::DecisionFactory)

        @model_router = Atlas::Router::DecisionFactory.build_resolve_model(config_root: @config_root)
      rescue StandardError
        nil
      end

      def resolve_agent(owner)
        return nil unless @agent_registry

        if owner[:agent_id]
          result = @agent_registry.find(owner[:agent_id])
          return result.value! if result.success?
        end
        nil
      end

      def role_soul(role)
        return "" unless @team_registry && role

        profile = @team_registry.role_profile(role)
        return "" unless profile.success?

        Atlas::Team::SoulLoader.new.load(profile.value!)
      rescue StandardError
        ""
      end

      def default_memory_scope
        @surface == :web ? "project:web" : "project:discord"
      end

      def persist_user_message(thread, content, message_id)
        return unless @conversation_store && thread

        @conversation_store.append_message!(
          thread_id: thread[:id],
          role: "user",
          content: content,
          channel_message_id: message_id
        )
      end

      def pairing_flow(user_id:, channel_id:, content:, message_id:)
        if @pairing_policy.try_pair(user_id: user_id, content: content)
          @adapter.reply(
            channel_id: channel_id,
            content: "Paired. Add `#{user_id}` to `allowed_users` in discord.yml to persist.",
            reference_message_id: message_id
          )
          return success(:paired)
        end

        @adapter.reply(
          channel_id: channel_id,
          content: @pairing_policy.rejection_message(user_id: user_id),
          reference_message_id: message_id
        )
        success(:rejected)
      end

      def registry_for(owner, agent: nil)
        return @role_tools.for_role(owner[:role], agent: agent) if @role_tools && owner[:role]

        @tool_registry
      end

      def execution_context(session_id, owner, agent: nil)
        role_profile = nil
        if @team_registry && owner[:role]
          result = @team_registry.role_profile(owner[:role])
          role_profile = result.value! if result.success?
        end
        surface = @surface == :web ? :admin : @surface
        security = Atlas::Tools::SessionSecurity.build(
          surface: surface,
          agent: agent,
          role: role_profile,
          cwd: Dir.pwd
        )
        isolation = security[:isolation]
        Thread.current[:atlas_isolation] = isolation
        log_isolation!(session_id, isolation, owner, agent)

        Atlas::Tools::ExecutionContext.new(
          memory_store: @memory_store,
          session_id: session_id,
          team_id: owner[:team],
          role: owner[:role],
          escalate_count: owner[:escalate_count].to_i,
          delegation_bus: @delegation_bus,
          shell_approval: @tool_registry.shell_approval,
          **security.except(:egress_proxy, :isolation)
        )
      end

      def capability_context_for(registry, execution_ctx, role:)
        base = registry.capability_context
        profile = execution_ctx.security_profile
        return base.with(role: role) unless profile

        base.with_security_profile(profile).with(role: role)
      end

      def log_isolation!(session_id, isolation, owner, agent)
        return unless isolation && defined?(Atlas::Runtime::SessionLogRecorder)

        Atlas::Runtime::SessionLogRecorder.append_current(
          source: "security",
          payload: isolation.merge(
            "agent_id" => agent&.id || owner[:agent_id],
            "role" => owner[:role],
            "team" => owner[:team],
            "session_id" => session_id
          )
        )
      rescue StandardError
        nil
      end

      def isolation_progress(isolation)
        mode = isolation.is_a?(Hash) ? (isolation["mode"] || isolation[:mode]) : nil
        mode.to_s.empty? ? "Thinking…" : "Thinking… · #{mode}"
      end

      def compose_message(content, owner)
        summary = owner[:summary]
        return content if summary.to_s.empty?

        "#{content}\n\n[handoff]\n#{summary}"
      end

      def apply_owner_handoff(user_id)
        return unless @delegation_bus

        owner = @delegation_bus.take_owner!
        return unless owner

        @session_registry.set_owner!(
          user_id: user_id,
          team: owner[:team],
          role: owner[:role],
          escalate_count: owner[:escalate_count],
          summary: owner[:summary]
        )
      end

      def deliver_turn(result, channel_id, message_id, user_id, thread, user_content, stream_id: nil, user_persisted: false, isolation: nil)
        if result.success?
          payload = result.value!
          @session_registry.track_turn!(user_id: user_id, turn_id: payload[:turn_id])
          @session_registry.clear_turn!(user_id: user_id)
          assistant = payload[:assistant_message].to_s
          if @conversation_store && thread
            persist_user_message(thread, user_content, message_id) unless user_persisted
            @conversation_store.append_message!(
              thread_id: thread[:id],
              role: "assistant",
              content: assistant,
              turn_id: payload[:turn_id]
            )
            payload = payload.merge(thread_id: thread[:id])
          end
          finish_assistant(channel_id, message_id, stream_id, thread, assistant, isolation: isolation)
          success(payload)
        else
          err = "Error: #{result.failure}"
          if @conversation_store && thread && user_persisted
            @conversation_store.append_message!(
              thread_id: thread[:id],
              role: "assistant",
              content: err
            )
          end
          finish_assistant(channel_id, message_id, stream_id, thread, err, isolation: isolation)
          failure(result.failure)
        end
      end

      def finish_assistant(channel_id, message_id, stream_id, thread, text, isolation: nil)
        if live_chat? && stream_id
          publish_live(channel_id, {
                         id: stream_id,
                         role: "assistant",
                         content: text.to_s,
                         streaming: false,
                         isolation: isolation,
                         thread_id: thread&.dig(:id),
                         at: Time.now.utc.iso8601
                       })
        else
          deliver_reply(channel_id, message_id, text)
        end
      end

      def send_progress(channel_id, status)
        @adapter.send_message(channel_id: channel_id, content: status)
      end

      def deliver_reply(channel_id, message_id, text)
        @adapter.reply(channel_id: channel_id, content: text, reference_message_id: message_id)
      end
    end
  end
end
