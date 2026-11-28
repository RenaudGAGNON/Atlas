# frozen_string_literal: true

require "json"
require "rack"
require "yaml"
require "cgi"
require "fileutils"

module Atlas
  module Admin
    class App
      PUBLIC_PATHS = ["/health", "/", "/app", "/app/", "/assets"].freeze

      def initialize(
        db:,
        graph_store: nil,
        decisions_repo: nil,
        boot: nil,
        event_bus: nil,
        chat_bridge: nil,
        config_root: Dir.pwd,
        public_root: nil
      )
        @db = db
        @config_root = config_root
        @public_root = public_root || File.expand_path("../../../../public", __dir__)
        @mission_repo = Atlas::Mission::MissionRepository.new(db)
        @status = Atlas::Mission::GetMissionStatus.new(db)
        @decisions_repo = decisions_repo || Atlas::Memory::DecisionsRepository.new(db)
        @graph_store = graph_store || Atlas::Memory::DecisionGraphFactory.build
        @graph_pages = GraphPages.new(graph_store: @graph_store, decisions_repo: @decisions_repo)
        @auth = BearerAuth.new
        @event_bus = event_bus || RuntimeEventBus.new
        @event_store = build_event_store
        @audit = AuditStore.new(db)
        @boot = boot
        @chat_bridge = chat_bridge
        @privacy_store = build_privacy_store
        @approvals = begin
          require "atlas/supervisor"
          Atlas::Supervisor::DurableHumanApproval.new(db)
        rescue StandardError
          nil
        end
        @plugin_mounts = build_plugin_mounts
      end

      def call(env)
        request = Rack::Request.new(env)
        path = request.path_info

        return static_or_spa(request) if static_request?(path)

        if path == "/v1/chat/ws" && env["HTTP_UPGRADE"].to_s.downcase == "websocket"
          return chat_websocket(env, request)
        end

        if @auth.enabled? && !public_api?(path) && !@auth.authorized?(request)
          return @auth.challenge
        end

        return plugin_mount(request, path) if plugin_path?(path)
        return legacy_or_v1(request, path) if request.get? && legacy_path?(path)

        dispatch(request, path)
      rescue StandardError => e
        json(500, { error: e.message, class: e.class.name })
      end

      private

      def build_event_store
        return nil unless @db.table_exists?(:runtime_events)

        require "atlas/runtime"
        Atlas::Runtime::SequelEventStore.new(
          @db,
          on_flush: ->(rows) { @event_bus.publish_rows(rows) }
        )
      rescue StandardError
        nil
      end

      def build_privacy_store
        require "atlas/runtime"
        store = Atlas::Runtime::PrivacyRuleStore.new(config_root: @config_root, db: @db)
        Atlas::Runtime::PreLlmRedaction.configure_store!(store)
        store
      rescue StandardError
        nil
      end

      def build_plugin_mounts
        extensions = Array(@boot&.plugin_result&.admin_extensions)
        mounts = {}
        extensions.each do |ext|
          api = ext[:api] || {}
          mount = (api[:mount] || api["mount"]).to_s
          rack_class = api[:rack] || api["rack"]
          next if mount.empty? || rack_class.nil?

          app = resolve_rack_app(rack_class, ext)
          mounts[mount] = app if app
        end
        mounts
      end

      def resolve_rack_app(rack_class, ext)
        const = rack_class.to_s.split("::").inject(Object) { |m, n| m.const_get(n) }
        const.respond_to?(:new) ? const.new(root: ext[:root], db: @db) : const
      rescue NameError, StandardError
        nil
      end

      def static_request?(path)
        path == "/" || path == "/app" || path.start_with?("/app/") || path.start_with?("/assets/")
      end

      def plugin_path?(path)
        @plugin_mounts.keys.any? { |mount| path == mount || path.start_with?("#{mount}/") }
      end

      def legacy_path?(path)
        path == "/missions" || path.match?(%r{\A/missions/}) || path.match?(%r{\A/graph/})
      end

      def public_api?(path)
        path == "/health" || path == "/v1/health"
      end

      def plugin_mount(request, path)
        mount, app = @plugin_mounts.find { |m, _| path == m || path.start_with?("#{m}/") }
        return json(404, { error: "not found" }) unless app

        unless @auth.authorized?(request) || !@auth.enabled?
          return @auth.challenge
        end

        env = request.env.dup
        env["SCRIPT_NAME"] = mount
        env["PATH_INFO"] = path.delete_prefix(mount)
        env["PATH_INFO"] = "/" if env["PATH_INFO"].empty?
        app.call(env)
      end

      def legacy_or_v1(request, path)
        return health if path == "/health"
        return index_page if path == "/" || path.empty?
        return missions_index if path == "/missions"
        return mission_view(::Regexp.last_match(1)) if path.match(%r{\A/missions/([^/]+)/view\z})
        return mission_show(::Regexp.last_match(1)) if path.match(%r{\A/missions/([^/]+)\z})
        return graph_route(path) || json(404, { error: "not found" })
      end

      def dispatch(request, path)
        return health if path == "/health" || path == "/v1/health"
        return index_page if path == "/" || path.empty?

        case request.request_method
        when "GET" then get_routes(request, path)
        when "POST" then post_routes(request, path)
        when "PUT", "PATCH" then put_routes(request, path)
        when "DELETE" then delete_routes(request, path)
        else json(405, { error: "method not allowed" })
        end
      end

      def get_routes(request, path)
        return missions_index if path == "/v1/missions"
        return mission_show(::Regexp.last_match(1)) if path.match(%r{\A/v1/missions/([^/]+)\z})
        return mission_view(::Regexp.last_match(1)) if path.match(%r{\A/v1/missions/([^/]+)/view\z})
        return graph_route(path.delete_prefix("/v1")) if path.start_with?("/v1/graph/")
        return sessions_index(request) if path == "/v1/sessions"
        return session_events(request, ::Regexp.last_match(1)) if path.match(%r{\A/v1/sessions/([^/]+)/events\z})
        return session_stream(request, ::Regexp.last_match(1)) if path.match(%r{\A/v1/sessions/([^/]+)/events/stream\z})
        return session_metrics(::Regexp.last_match(1)) if path.match(%r{\A/v1/sessions/([^/]+)/metrics\z})
        return session_replay(::Regexp.last_match(1)) if path.match(%r{\A/v1/sessions/([^/]+)/replay\z})
        return session_trace(request, ::Regexp.last_match(1)) if path.match(%r{\A/v1/sessions/([^/]+)/trace\z})
        return session_log(request, ::Regexp.last_match(1)) if path.match(%r{\A/v1/sessions/([^/]+)/log\z})
        return approvals_index if path == "/v1/approvals"
        return plugins_index if path == "/v1/plugins"
        return plugin_show(::Regexp.last_match(1)) if path.match(%r{\A/v1/plugins/([^/]+)\z})
        return plugin_admin(::Regexp.last_match(1)) if path.match(%r{\A/v1/plugins/([^/]+)/admin\z})
        return skills_index if path == "/v1/skills"
        return workspaces_index if path == "/v1/workspaces"
        return workspace_show(::Regexp.last_match(1)) if path.match(%r{\A/v1/workspaces/([^/]+)\z})
        return tools_index(request) if path == "/v1/tools"
        return boot_summary if path == "/v1/system/boot"
        return doctor if path == "/v1/system/doctor"
        return doctor_repair(request) if path == "/v1/system/doctor/repair"
        return mcp_apps_index if path == "/v1/mcp/apps"
        return mcp_app_show(::Regexp.last_match(1)) if path.match(%r{\A/v1/mcp/apps/([^/]+)\z})
        return audit_index if path == "/v1/system/audit"
        return config_get("policy") if path == "/v1/config/policy"
        return config_get("guardrails") if path == "/v1/config/guardrails"
        return config_get("hooks") if path == "/v1/config/hooks"
        return config_get("router") if path == "/v1/config/router"
        return config_get("llm") if path == "/v1/config/llm"
        return llm_index if path == "/v1/llm"
        return config_get("atlas") if path == "/v1/config/atlas"
        return config_get("org") if path == "/v1/config/org"
        return privacy_get if path == "/v1/privacy"
        return improve_list(request) if path == "/v1/improve/proposals"
        return improve_show(::Regexp.last_match(1)) if path.match(%r{\A/v1/improve/proposals/([^/]+)\z})
        return improve_metrics(::Regexp.last_match(1)) if path.match(%r{\A/v1/improve/metrics/([^/]+)\z})
        return chat_messages(request) if path == "/v1/chat/messages"
        return chat_stream(request) if path == "/v1/chat/stream"
        return chat_threads(request) if path == "/v1/chat/threads"
        return chat_thread_show(::Regexp.last_match(1)) if path.match(%r{\A/v1/chat/threads/([^/]+)\z})
        return ui_schema(::Regexp.last_match(1)) if path.match(%r{\A/v1/ui/schemas/([^/]+)\z})
        return rex_list if path == "/v1/rex"
        return memory_search(request) if path == "/v1/memory/search"
        return memory_wiki(request) if path == "/v1/memory/wiki"
        return memories_decisions(request) if path == "/v1/memory/decisions"
        return swarm_status if path == "/v1/swarm"
        return teams_index if path == "/v1/teams"
        return roles_index if path == "/v1/roles"
        return agents_index if path == "/v1/agents"
        return models_index if path == "/v1/models"
        return agent_show(::Regexp.last_match(1)) if path.match(%r{\A/v1/agents/([^/]+)\z})
        return agent_memory(::Regexp.last_match(1), request) if path.match(%r{\A/v1/agents/([^/]+)/memory\z})
        return org_services if path == "/v1/org/services"
        return cron_index if path == "/v1/cron"
        return menu_index if path == "/v1/menu"
        return gateway_status if path == "/v1/gateway"

        legacy_or_v1(request, path)
      end

      def post_routes(request, path)
        return mission_start(request) if path == "/v1/missions"
        return mission_run(::Regexp.last_match(1)) if path.match(%r{\A/v1/missions/([^/]+)/run\z})
        return mission_resume(::Regexp.last_match(1), request) if path.match(%r{\A/v1/missions/([^/]+)/resume\z})
        return approval_resolve(::Regexp.last_match(1), request) if path.match(%r{\A/v1/approvals/([^/]+)/resolve\z})
        return system_reload(request) if path == "/v1/system/reload"
        return doctor_repair(request) if path == "/v1/system/doctor/repair"
        return improve_analyze(::Regexp.last_match(1)) if path.match(%r{\A/v1/improve/analyze/([^/]+)\z})
        return improve_apply(::Regexp.last_match(1)) if path.match(%r{\A/v1/improve/proposals/([^/]+)/apply\z})
        return improve_reject(::Regexp.last_match(1)) if path.match(%r{\A/v1/improve/proposals/([^/]+)/reject\z})
        return chat_post(request) if path == "/v1/chat/messages"
        return chat_thread_create(request) if path == "/v1/chat/threads"
        return chat_thread_message(::Regexp.last_match(1), request) if path.match(%r{\A/v1/chat/threads/([^/]+)/messages\z})
        return chat_thread_compress(::Regexp.last_match(1)) if path.match(%r{\A/v1/chat/threads/([^/]+)/compress\z})
        return chat_thread_artifact(::Regexp.last_match(1), request) if path.match(%r{\A/v1/chat/threads/([^/]+)/artifacts\z})
        return plugin_validate if path == "/v1/plugins/validate"
        return plugin_install(request) if path == "/v1/plugins/install"
        return plugin_enable(::Regexp.last_match(1)) if path.match(%r{\A/v1/plugins/([^/]+)/enable\z})
        return plugin_disable(::Regexp.last_match(1)) if path.match(%r{\A/v1/plugins/([^/]+)/disable\z})
        return workspace_create(request) if path == "/v1/workspaces"
        return workspace_handoff(::Regexp.last_match(1), request) if path.match(%r{\A/v1/workspaces/([^/]+)/handoff\z})
        return workspace_turn(::Regexp.last_match(1), request) if path.match(%r{\A/v1/workspaces/([^/]+)/turn\z})
        return workspace_member(::Regexp.last_match(1), request) if path.match(%r{\A/v1/workspaces/([^/]+)/members\z})
        return session_handoff(::Regexp.last_match(1), request) if path.match(%r{\A/v1/sessions/([^/]+)/handoff\z})
        return rex_run(request) if path == "/v1/rex/weekly"
        return memory_retain(request) if path == "/v1/memory/retain"
        return export_trajectories(request) if path == "/v1/export/trajectories"
        return privacy_preview(request) if path == "/v1/privacy/preview"
        return agents_create(request) if path == "/v1/agents"
        return agent_bind(::Regexp.last_match(1), request) if path.match(%r{\A/v1/agents/([^/]+)/bindings\z})
        return agent_memory_retain(::Regexp.last_match(1), request) if path.match(%r{\A/v1/agents/([^/]+)/memory\z})

        json(404, { error: "not found" })
      end

      def put_routes(request, path)
        return config_put("policy", request) if path == "/v1/config/policy"
        return config_put("guardrails", request) if path == "/v1/config/guardrails"
        return config_put("hooks", request) if path == "/v1/config/hooks"
        return config_put("router", request) if path == "/v1/config/router"
        return config_put("llm", request) if path == "/v1/config/llm"
        return llm_put(request) if path == "/v1/llm"
        return config_put("atlas", request) if path == "/v1/config/atlas"
        return config_put("org", request) if path == "/v1/config/org"
        return privacy_put(request) if path == "/v1/privacy"
        return agents_update(::Regexp.last_match(1), request) if path.match(%r{\A/v1/agents/([^/]+)\z})
        return chat_thread_update(::Regexp.last_match(1), request) if path.match(%r{\A/v1/chat/threads/([^/]+)\z})

        json(404, { error: "not found" })
      end

      def delete_routes(request, path)
        return agents_delete(::Regexp.last_match(1)) if path.match(%r{\A/v1/agents/([^/]+)\z})
        return agent_unbind(::Regexp.last_match(1), request) if path.match(%r{\A/v1/agents/([^/]+)/bindings\z})
        return chat_thread_delete(::Regexp.last_match(1)) if path.match(%r{\A/v1/chat/threads/([^/]+)\z})

        json(404, { error: "not found" })
      end

      # --- Health / index / static ---

      def health
        json(200, {
               status: "ok",
               surface: "atlas-admin",
               api: "/v1",
               auth: @auth.enabled? ? "bearer" : "open",
               bind_hint: "127.0.0.1:3847"
             })
      end

      def index_page
        spa_index
      end

      def static_or_spa(request)
        path = request.path_info
        return spa_index if path == "/" || path == "/app" || path == "/app/"

        relative =
          if path.start_with?("/assets/")
            path.delete_prefix("/")
          elsif path.start_with?("/app/")
            rest = path.delete_prefix("/app/")
            rest.empty? ? "index.html" : rest
          else
            path.delete_prefix("/")
          end
        relative = "index.html" if relative.empty?

        file = File.join(@public_root, relative)
        return spa_index unless File.file?(file)

        body = File.binread(file)
        type = content_type_for(file)
        [200, { "content-type" => type }, [body]]
      end

      def spa_index
        file = File.join(@public_root, "index.html")
        if File.file?(file)
          [200, { "content-type" => "text/html; charset=utf-8" }, [File.read(file)]]
        else
          html(200, fallback_spa_html)
        end
      end

      def content_type_for(file)
        case File.extname(file)
        when ".js" then "application/javascript"
        when ".css" then "text/css"
        when ".json" then "application/json"
        when ".svg" then "image/svg+xml"
        else "text/html; charset=utf-8"
        end
      end

      def fallback_spa_html
        <<~HTML
          <!DOCTYPE html>
          <html lang="en"><head><meta charset="utf-8"><title>Atlas Operator</title>
          <link rel="stylesheet" href="/assets/app.css"></head>
          <body><div id="root"></div><script src="/assets/app.js"></script></body></html>
        HTML
      end

      # --- Missions (legacy + v1) ---

      def missions_index
        missions = @mission_repo.list.map { |mission| serialize_mission(mission) }
        json(200, { missions: missions })
      end

      def mission_show(mission_id)
        payload = mission_payload(mission_id)
        return payload if payload.is_a?(Array)

        json(200, {
               mission: serialize_mission(payload[:mission]),
               blackboard: payload[:blackboard],
               step_summary: payload[:step_summary]
             })
      end

      def mission_view(mission_id)
        payload = mission_payload(mission_id)
        return payload if payload.is_a?(Array)

        response = MissionView.new.call(
          mission: payload[:mission],
          blackboard: payload[:blackboard],
          step_summary: payload[:step_summary]
        )
        html(200, response.web_view_html)
      end

      def mission_payload(mission_id)
        result = @status.call(mission_id: Rack::Utils.unescape(mission_id))
        return json(404, { error: result.failure.message }) if result.failure?

        result.value!
      end

      def mission_start(request)
        body = parse_json(request)
        path = body["path"] || body[:path]
        return json(400, { error: "path required" }) unless path

        require "atlas/mission"
        result = Atlas::Mission::StartMission.new(@db).call(path: path)
        return json(422, { error: result.failure.message }) if result.failure?

        mission = result.value!
        @audit.record!(action: "mission.start", resource: mission.id.to_s, payload: { path: path })
        json(201, { mission: serialize_mission(mission) })
      end

      def mission_run(mission_id)
        require "atlas/supervisor"
        result = Atlas::Supervisor::RunMission.new(@db).call(mission_id: Rack::Utils.unescape(mission_id))
        return json(422, { error: result.failure.message }) if result.failure?

        @audit.record!(action: "mission.run", resource: mission_id)
        value = result.value!
        json(200, value.is_a?(Hash) ? value : { ok: true, mission_id: mission_id })
      rescue StandardError => e
        json(500, { error: e.message })
      end

      def mission_resume(mission_id, request)
        body = parse_json(request)
        require "atlas/mission"
        result = Atlas::Mission::ResumeFromCheckpoint.new(@db).call(
          mission_id: Rack::Utils.unescape(mission_id),
          checkpoint_id: body["checkpoint_id"] || body[:checkpoint_id]
        )
        return json(422, { error: result.failure.message }) if result.failure?

        @audit.record!(action: "mission.resume", resource: mission_id)
        json(200, { ok: true })
      rescue NameError, StandardError => e
        json(500, { error: e.message })
      end

      def graph_route(path)
        return html(200, @graph_pages.html(::Regexp.last_match(1))) if path.match(%r{\A/graph/([^/]+)/view\z})
        return json(200, @graph_pages.json(::Regexp.last_match(1))) if path.match(%r{\A/graph/([^/]+)\z})

        nil
      end

      # --- Sessions / observability ---

      def sessions_index(request)
        ensure_event_store!
        limit = Integer(request.params["limit"] || 50)
        since = request.params["since"]
        if since
          ids = @event_store.session_ids_between(since: Time.parse(since), until_time: Time.now.utc)
          return json(200, { sessions: ids.map { |id| { id: id } } })
        end

        rows = @event_store.recent_sessions(limit: limit)
        json(200, { sessions: rows.map { |r| { id: r[:session_id], last_at: r[:last_at] } } })
      end

      def session_events(request, session_id)
        ensure_event_store!
        after_id = Integer(request.params["after_id"] || 0)
        rows = @event_store.stream(session_id: session_id, after_id: after_id)
        json(200, { session_id: session_id, events: rows.map { |r| serialize_event(r) } })
      end

      def session_stream(request, session_id)
        ensure_event_store!
        after_id = Integer(request.params["after_id"] || 0)
        body = Enumerator.new do |y|
          y << "retry: 2000\n\n"
          loop do
            rows = @event_store.stream(session_id: session_id, after_id: after_id)
            rows.each do |row|
              after_id = row[:id] if row[:id] && row[:id] > after_id
              y << "id: #{row[:id]}\ndata: #{JSON.generate(serialize_event(row))}\n\n"
            end
            sleep 0.5
          end
        end
        [200, {
          "content-type" => "text/event-stream",
          "cache-control" => "no-cache",
          "connection" => "keep-alive",
          "x-accel-buffering" => "no"
        }, body]
      end

      def session_metrics(session_id)
        ensure_event_store!
        require "atlas/runtime"
        result = Atlas::Runtime::SessionMetricsAggregator.new(event_store: @event_store).call(session_id: session_id)
        return json(422, { error: result.failure.message }) if result.failure?

        json(200, result.value!.to_h)
      end

      def session_replay(session_id)
        ensure_event_store!
        require "atlas/runtime"
        result = Atlas::Runtime::ReplaySession.new(event_store: @event_store).call(session_id: session_id)
        return json(422, { error: result.failure.message }) if result.failure?

        json(200, result.value!)
      end

      def session_trace(request, session_id)
        ensure_event_store!
        require "atlas/runtime"
        kind = request.params["kind"]
        result = Atlas::Runtime::TraceSession.new(event_store: @event_store).call(session_id: session_id, kind: kind)
        return json(422, { error: result.failure.message }) if result.failure?

        json(200, result.value!)
      end

      def session_log(request, session_id)
        ensure_event_store!
        require "atlas/runtime"
        source = request.params["source"]
        result = Atlas::Runtime::SessionLogQuery.new(event_store: @event_store).call(
          session_id: session_id,
          source: source
        )
        return json(422, { error: result.failure.message }) if result.failure?

        json(200, result.value!)
      end

      def serialize_event(row)
        payload = row[:payload]
        payload = JSON.parse(payload, symbolize_names: true) if payload.is_a?(String)
        {
          id: row[:id],
          session_id: row[:session_id],
          turn_id: row[:turn_id],
          kind: row[:kind],
          payload: payload,
          occurred_at: row[:occurred_at]
        }
      end

      def ensure_event_store!
        raise "runtime_events unavailable" unless @event_store
      end

      # --- Approvals ---

      def approvals_index
        return json(503, { error: "approvals unavailable" }) unless @approvals

        rows = @approvals.list_pending.map do |row|
          ctx = decode_approval_context(row[:context])
          {
            id: row[:id],
            action: row[:action],
            status: row[:status],
            created_at: row[:created_at],
            expires_at: row[:expires_at],
            tool: ctx["tool"] || ctx[:tool],
            params: ctx["params"] || ctx[:params],
            digest: row[:action_digest]
          }
        end
        json(200, { approvals: rows })
      end

      def decode_approval_context(raw)
        case raw
        when Hash then raw.transform_keys(&:to_s)
        when String then JSON.parse(raw)
        else {}
        end
      rescue StandardError
        {}
      end

      def approval_resolve(request_id, request)
        return json(503, { error: "approvals unavailable" }) unless @approvals

        body = parse_json(request)
        approved = body.key?("approved") ? body["approved"] : body[:approved]
        approved = true if approved.nil?
        result = @approvals.resolve(
          request_id: request_id,
          approved: approved,
          reason: body["reason"] || body[:reason]
        )
        @audit.record!(action: "approval.resolve", resource: request_id, payload: result)
        json(200, result)
      end

      # --- Plugins / tools / menu ---

      def plugins_index
        manifests = plugin_manifests
        extensions = Array(@boot&.plugin_result&.admin_extensions)
        json(200, {
               plugins: manifests.map { |m| serialize_plugin(m, extensions) },
               removed_tools: Array(@boot&.plugin_result&.removed_tools)
             })
      end

      def plugin_show(name)
        manifest = plugin_manifests.find { |m| m[:name].to_s == name }
        return json(404, { error: "not found" }) unless manifest

        extensions = Array(@boot&.plugin_result&.admin_extensions)
        json(200, serialize_plugin(manifest, extensions))
      end

      def plugin_admin(name)
        ext = Array(@boot&.plugin_result&.admin_extensions).find { |e| e[:name].to_s == name }
        return json(404, { error: "no admin extension" }) unless ext

        json(200, ext)
      end

      def plugin_validate
        require "atlas/plugins"
        manifests = Atlas::Plugins::Loader.new.discover
        @audit.record!(action: "plugins.validate", payload: { count: manifests.size })
        json(200, { ok: true, count: manifests.size, names: manifests.map { |m| m[:name] } })
      end

      def plugin_enable(name)
        state_path = plugin_state_path
        state = load_plugin_state(state_path)
        state["disabled"] = Array(state["disabled"]).reject { |n| n.to_s == name.to_s }
        FileUtils.mkdir_p(File.dirname(state_path))
        File.write(state_path, YAML.dump(state))
        @audit.record!(action: "plugins.enable", resource: name)
        json(200, { ok: true, name: name, enabled: true })
      end

      def plugin_disable(name)
        state_path = plugin_state_path
        state = load_plugin_state(state_path)
        state["disabled"] = (Array(state["disabled"]) + [name.to_s]).uniq
        FileUtils.mkdir_p(File.dirname(state_path))
        File.write(state_path, YAML.dump(state))
        @audit.record!(action: "plugins.disable", resource: name)
        json(200, { ok: true, name: name, enabled: false })
      end

      def plugin_install(request)
        body = parse_json(request)
        source = (body["source"] || body[:source]).to_s
        return json(400, { error: "source required" }) if source.empty?

        require "atlas/supervisor"
        store = Atlas::Supervisor::ToolStagingStore.new
        item = store.stage_plugin!(source_dir: source)
        @audit.record!(action: "plugins.install", resource: item.name, payload: { staging_id: item.id })
        json(200, { ok: true, staging_id: item.id, name: item.name, status: item.status })
      rescue StandardError => e
        json(400, { error: e.message })
      end

      def plugin_state_path
        File.join(Dir.pwd, ".atlas/plugins/state.yml")
      end

      def load_plugin_state(path)
        return { "disabled" => [] } unless File.file?(path)

        YAML.safe_load_file(path) || { "disabled" => [] }
      rescue StandardError
        { "disabled" => [] }
      end

      def skills_index
        require "atlas/context"
        require "atlas/supervisor"
        catalog = Atlas::Context::SkillCatalog.new.discover.map do |s|
          { name: s.name, description: s.description, path: s.path }
        end
        promoted = Atlas::Supervisor::ToolStagingStore.new.promoted_registry["skills"] || []
        json(200, { skills: catalog, promoted: promoted })
      rescue StandardError => e
        json(200, { skills: [], promoted: [], error: e.message })
      end

      def workspace_store
        @workspace_store ||= Atlas::Runtime::SharedWorkspaceStore.new(db: @db)
      end

      def workspaces_index
        json(200, { workspaces: workspace_store.list })
      rescue StandardError => e
        json(200, { workspaces: [], error: e.message })
      end

      def workspace_show(id)
        ws = workspace_store.find(id)
        return json(404, { error: "not found" }) unless ws

        json(200, ws)
      end

      def workspace_create(request)
        body = parse_json(request)
        ws = workspace_store.create!(
          project_slug: body["project_slug"] || body[:project_slug] || "default",
          team_id: body["team_id"] || body[:team_id] || "dev",
          owner_id: body["owner_id"] || body[:owner_id] || "operator",
          session_id: body["session_id"] || body[:session_id]
        )
        @audit.record!(action: "workspace.create", resource: ws[:id])
        json(200, ws)
      rescue StandardError => e
        json(400, { error: e.message })
      end

      def workspace_handoff(id, request)
        body = parse_json(request)
        to_user = body["to_user"] || body[:to_user]
        return json(400, { error: "to_user required" }) if to_user.to_s.empty?

        ws = workspace_store.handoff!(
          workspace_id: id,
          to_user: to_user,
          from_user: body["from_user"] || body[:from_user]
        )
        @audit.record!(action: "workspace.handoff", resource: id, payload: { to_user: to_user })
        json(200, ws)
      rescue StandardError => e
        json(400, { error: e.message })
      end

      def workspace_turn(id, request)
        body = parse_json(request)
        user_id = body["user_id"] || body[:user_id] || "operator"
        result = workspace_store.acquire_turn!(workspace_id: id, user_id: user_id)
        json(result[:ok] ? 200 : 409, result)
      rescue StandardError => e
        json(400, { error: e.message })
      end

      def workspace_member(id, request)
        body = parse_json(request)
        user_id = body["user_id"] || body[:user_id]
        role = body["role"] || body[:role] || "viewer"
        return json(400, { error: "user_id required" }) if user_id.to_s.empty?

        ws = workspace_store.add_member!(workspace_id: id, user_id: user_id, role: role)
        scopes = workspace_store.memory_scopes_for(workspace_id: id, user_id: user_id)
        @audit.record!(action: "workspace.member", resource: id, payload: { user_id: user_id, role: role })
        json(200, ws.merge(memory_scopes: scopes))
      rescue StandardError => e
        json(400, { error: e.message })
      end

      def session_handoff(session_id, request)
        body = parse_json(request)
        to_user = body["to_user"] || body[:to_user]
        return json(400, { error: "to_user required" }) if to_user.to_s.empty?

        ws = workspace_store.list.find { |w| w[:session_id].to_s == session_id.to_s }
        unless ws
          ws = workspace_store.create!(
            project_slug: "session",
            team_id: "dev",
            owner_id: body["from_user"] || body[:from_user] || "operator",
            session_id: session_id
          )
        end
        updated = workspace_store.handoff!(
          workspace_id: ws[:id],
          to_user: to_user,
          from_user: body["from_user"] || body[:from_user]
        )
        json(200, updated)
      rescue StandardError => e
        json(400, { error: e.message })
      end

      def serialize_plugin(manifest, extensions)
        ext = extensions.find { |e| e[:name].to_s == manifest[:name].to_s }
        state = load_plugin_state(plugin_state_path)
        disabled = Array(state["disabled"]).map(&:to_s)
        {
          name: manifest[:name],
          version: manifest[:version],
          hooks: manifest[:hooks],
          tools: manifest[:tools],
          skills: manifest[:skills],
          capabilities: manifest[:capabilities],
          enabled: !disabled.include?(manifest[:name].to_s),
          admin: ext
        }
      end

      def plugin_manifests
        return Array(@boot&.plugins) if @boot

        require "atlas/plugins"
        Atlas::Plugins::Loader.new.discover
      rescue StandardError
        []
      end

      def tools_index(request)
        registry = @boot&.registry
        return json(200, { tools: [] }) unless registry

        role = request.params["role"]
        list = if role && @boot.role_tools
                 @boot.role_tools.for_role(role).list
               else
                 registry.list
               end
        json(200, { tools: list, surface: @boot.surface })
      end

      def menu_index
        core = [
          { id: "dashboard", label: "Dashboard", path: "#/dashboard", group: "ops" },
          { id: "executions", label: "Executions", path: "#/executions", group: "ops" },
          { id: "chat", label: "Chat", path: "#/chat", group: "ops" },
          { id: "missions", label: "Missions", path: "#/missions", group: "ops" },
          { id: "governance", label: "Governance", path: "#/governance", group: "ops" },
          { id: "llm", label: "LLM", path: "#/llm", group: "ops" },
          { id: "privacy", label: "Privacy", path: "#/privacy", group: "ops" },
          { id: "settings", label: "Settings", path: "#/settings", group: "ops" },
          { id: "org", label: "Org", path: "#/org", group: "org" },
          { id: "agents", label: "Agents", path: "#/agents", group: "org" },
          { id: "memory", label: "Memory", path: "#/memory", group: "org" },
          { id: "workspaces", label: "Workspaces", path: "#/workspaces", group: "org" },
          { id: "improve", label: "Improve / REX", path: "#/improve", group: "improve" },
          { id: "plugins", label: "Plugins", path: "#/plugins", group: "plugins" },
          { id: "mcp-apps", label: "MCP Apps", path: "#/mcp-apps", group: "plugins" }
        ]
        plugin_menus = Array(@boot&.plugin_result&.admin_extensions).flat_map do |ext|
          Array(ext[:menu]).map do |item|
            item = item.transform_keys(&:to_sym) if item.respond_to?(:transform_keys)
            path = normalize_menu_hash(item[:path].to_s, item[:id])
            {
              id: item[:id],
              label: item[:label] || item[:id],
              path: path,
              icon: item[:icon],
              group: "plugins"
            }
          end
        end
        groups = [
          { id: "ops", label: "Ops" },
          { id: "org", label: "Org" },
          { id: "improve", label: "Improve" },
          { id: "plugins", label: "Plugins" }
        ]
        json(200, { menu: core + plugin_menus, groups: groups })
      end

      def ui_schema(name)
        schema = UiSchema.new(config_root: @config_root).load(name)
        json(200, schema)
      rescue Errno::ENOENT
        json(404, { error: "schema not found" })
      end

      def normalize_menu_hash(path, id)
        return "#/#{id}" if path.nil? || path.empty?
        return "#/dashboard" if path == "/app" || path == "/app/" || path == "#" || path == "#/"

        if (idx = path.index("#"))
          hash = path[idx..]
          return "#/dashboard" if hash == "#" || hash == "#/"
          return hash.start_with?("#/") ? hash : "#/#{hash.delete_prefix("#")}"
        end

        return "#/#{path.delete_prefix("/app/")}" if path.start_with?("/app/")

        path.start_with?("#") ? path : "#/#{id}"
      end

      def teams_index
        dir = File.join(@config_root, "config/teams")
        teams = Dir.glob(File.join(dir, "*.yml")).filter_map do |path|
          data = YAML.safe_load_file(path) || {}
          team = data["team"] || data[:team] || data
          {
            id: File.basename(path, ".yml"),
            name: team["name"] || team[:name] || team["id"] || team[:id],
            roles: team["roles"] || team[:roles] || data["roles"] || data[:roles],
            workflows: team["workflows"] || team[:workflows] || data["workflows"] || data[:workflows],
            path: path
          }
        end
        json(200, { teams: teams })
      end

      def roles_index
        dir = File.join(@config_root, "config/roles")
        roles = Dir.glob(File.join(dir, "*.yml")).filter_map do |path|
          data = YAML.safe_load_file(path) || {}
          id = File.basename(path, ".yml")
          soul = File.join(dir, "#{id}.md")
          {
            id: id,
            toolset: data["toolset"] || data[:toolset],
            forbidden: data["forbidden"] || data[:forbidden],
            soul: File.file?(soul),
            path: path
          }
        end
        json(200, { roles: roles })
      end

      def agent_registry
        @agent_registry ||= Atlas::Team::AgentRegistry.new(config_root: @config_root)
      end

      def agents_index
        agents = agent_registry.list.map { |agent| serialize_agent(agent) }
        json(200, { agents: agents })
      end

      def agent_show(id)
        result = agent_registry.find(id)
        return json(404, { error: result.failure.message }) if result.failure?

        json(200, { agent: serialize_agent(result.value!, include_soul: true) })
      end

      def agents_create(request)
        body = parse_json(request)
        agent = agent_registry.create!(body)
        @audit&.record(action: "agents.create", target: agent.id, payload: { role: agent.role })
        json(201, { agent: serialize_agent(agent, include_soul: true) })
      rescue Atlas::Types::ValidationError, Atlas::Types::NotFoundError => e
        json(422, { error: e.message })
      end

      def agents_update(id, request)
        body = parse_json(request)
        agent = agent_registry.update!(id, body)
        @audit&.record(action: "agents.update", target: id, payload: {
                          name: body["name"] || body[:name],
                          role: body["role"] || body[:role],
                          team: body["team"] || body[:team],
                          enabled: body.key?("enabled") ? body["enabled"] : body[:enabled]
                        })
        json(200, { agent: serialize_agent(agent, include_soul: true) })
      rescue Atlas::Types::ValidationError, Atlas::Types::NotFoundError => e
        json(422, { error: e.message })
      end

      def agents_delete(id)
        agent_registry.delete!(id)
        @audit&.record(action: "agents.delete", target: id)
        json(200, { deleted: id })
      rescue Atlas::Types::NotFoundError => e
        json(404, { error: e.message })
      end

      def agent_bind(id, request)
        body = parse_json(request)
        result = agent_registry.find(id)
        return json(404, { error: result.failure.message }) if result.failure?

        agent = result.value!
        bindings = agent.bindings.map(&:to_h)
        bindings << {
          "surface" => (body["surface"] || "discord").to_s,
          "channel_id" => body["channel_id"].to_s,
          "meta" => body["meta"] || {}
        }
        updated = agent_registry.update!(id, "bindings" => bindings)
        json(200, { agent: serialize_agent(updated) })
      rescue Atlas::Types::ValidationError => e
        json(422, { error: e.message })
      end

      def agent_unbind(id, request)
        body = parse_json(request)
        result = agent_registry.find(id)
        return json(404, { error: result.failure.message }) if result.failure?

        surface = (body["surface"] || "discord").to_s
        channel_id = body["channel_id"].to_s
        bindings = result.value!.bindings.map(&:to_h).reject do |b|
          b["surface"] == surface && b["channel_id"] == channel_id
        end
        updated = agent_registry.update!(id, "bindings" => bindings)
        json(200, { agent: serialize_agent(updated) })
      end

      def agent_memory(id, request)
        result = agent_registry.find(id)
        return json(404, { error: result.failure.message }) if result.failure?

        agent = result.value!
        query = request.params["q"].to_s
        store = memory_store_for_admin
        hits = store.recall(query: query, scope: agent.memory_scope, limit: 20)
        json(200, { agent_id: id, scope: agent.memory_scope, hits: hits })
      end

      def agent_memory_retain(id, request)
        result = agent_registry.find(id)
        return json(404, { error: result.failure.message }) if result.failure?

        agent = result.value!
        body = parse_json(request)
        content = (body["content"] || body[:content]).to_s
        return json(422, { error: "content required" }) if content.empty?

        store = memory_store_for_admin
        store.retain(
          context: {
            content: content,
            scope: agent.memory_scope,
            cognitive_type: (body["cognitive_type"] || :episodic).to_sym
          }
        )
        json(200, { retained: true, scope: agent.memory_scope })
      end

      def models_index
        require "atlas/runtime"
        resolver = Atlas::Runtime::ModelResolver.new(config_root: @config_root)
        json(200, {
               models: resolver.list,
               providers: resolver.list_providers,
               default: resolver.default_model_ref
             })
      end

      def llm_index
        require "atlas/runtime"
        resolver = Atlas::Runtime::ModelResolver.new(config_root: @config_root)
        json(200, {
               config: Atlas::Runtime::LlmConfig.load(config_root: @config_root),
               providers: resolver.list_providers,
               models: resolver.list,
               default_model: resolver.default_model_ref
             })
      end

      def llm_put(request)
        require "atlas/runtime"
        body = parse_json(request)
        data = body["config"] || body[:config] || body
        saved = Atlas::Runtime::LlmConfig.save(data, config_root: @config_root)
        @audit.record!(action: "llm.put", payload: { providers: saved["providers"]&.keys, models: saved["models"]&.keys })
        json(200, { ok: true, config: saved })
      end

      def serialize_agent(agent, include_soul: false)
        payload = {
          id: agent.id,
          name: agent.name,
          role: agent.role,
          team: agent.team,
          soul_path: agent.soul_path,
          memory_scope: agent.memory_scope,
          bindings: agent.bindings.map(&:to_h),
          enabled: agent.enabled,
          description: agent.description,
          model: agent.model,
          soul_present: agent_registry.soul_present?(agent),
          trust: agent.trust,
          isolation: agent.isolation,
          permission_preset: agent.permission_preset,
          network_profile: agent.network_profile,
          credential_scopes: agent.credential_scopes
        }
        payload[:soul] = agent_registry.load_soul(agent) if include_soul
        payload[:execution] = agent_execution_info(agent)
        payload
      end

      def agent_execution_info(agent)
        require "atlas/tools"
        role_profile = nil
        if @boot&.respond_to?(:team_registry) && @boot.team_registry && agent.role
          result = @boot.team_registry.role_profile(agent.role)
          role_profile = result.value! if result.success?
        end
        stack = Atlas::Tools::SessionSecurity.build(
          surface: :admin,
          agent: agent,
          role: role_profile,
          cwd: Dir.pwd
        )
        stack[:isolation]
      rescue StandardError
        nil
      end

      def memory_store_for_admin
        @memory_store_for_admin ||= begin
          Atlas::Memory::SequelMemoryStore.new(@db)
        rescue StandardError
          Atlas::Memory::InMemoryStore.new
        end
      end

      def org_services
        if @boot&.org_registry
          services = @boot.org_registry.list.map do |svc|
            {
              id: svc.id,
              team: svc.team,
              orchestrator_role: svc.orchestrator_role,
              discord_channels: svc.discord_channels,
              escalation_order: svc.escalation_order
            }
          end
          return json(200, {
                        services: services,
                        max_subagent_depth: @boot.org_registry.max_subagent_depth,
                        max_escalations: @boot.org_registry.max_escalations
                      })
        end

        path = File.join(@config_root, "config/org.yml")
        data = File.file?(path) ? YAML.safe_load_file(path) : {}
        json(200, { org: data })
      end

      def cron_index
        rows = if @db.table_exists?(:cron_runs)
                 @db[:cron_runs].order(Sequel.desc(:fired_at)).limit(100).all
               else
                 []
               end
        workflows = Dir.glob(File.join(@config_root, "examples/workflows/**/*.yml")).select do |path|
          File.read(path).include?("cron ")
        rescue StandardError
          false
        end
        jobs = if @db.table_exists?(:scheduled_jobs)
                 @db[:scheduled_jobs].order(Sequel.desc(:created_at)).limit(100).all
               else
                 []
               end
        json(200, { runs: rows, workflow_paths: workflows, scheduled_jobs: jobs })
      end

      def chat_websocket(env, request)
        ensure_chat!
        token = request.params["token"].to_s
        token = request.get_header("HTTP_AUTHORIZATION").to_s.sub(/\ABearer\s+/i, "") if token.empty?
        expected = ENV.fetch("ATLAS_OPERATOR_TOKEN", nil)
        ChatWebSocket.new(
          chat_bridge: @chat_bridge,
          channel_id: request.params["channel_id"] || "web-default",
          auth_token: token,
          expected_token: expected.to_s.empty? ? nil : expected
        ).call(env)
      end

      # --- System ---

      def boot_summary
        return json(200, { surface: nil, plugins: [] }) unless @boot

        json(200, {
               surface: @boot.surface,
               plugins: @boot.plugins.map { |m| m[:name] },
               skill_roots: @boot.skill_roots,
               removed_tools: Array(@boot.plugin_result&.removed_tools),
               admin_extensions: Array(@boot.plugin_result&.admin_extensions).map { |e| e[:name] }
             })
      end

      def doctor
        checks = {
          database: !@db.nil?,
          runtime_events: @db.table_exists?(:runtime_events),
          auth_enabled: @auth.enabled?,
          redis: !ENV["REDIS_URL"].to_s.empty?,
          operator_token_set: @auth.enabled?
        }
        json(200, { status: checks.values.all? ? "ok" : "degraded", checks: checks })
      end

      def doctor_repair(request)
        require "atlas/cli"
        dry_run = request.params["dry_run"].to_s != "0"
        dry_run = true if request.request_method == "GET"
        if request.request_method == "POST"
          body = parse_json(request) rescue {}
          dry_run = body.fetch("dry_run", body.fetch(:dry_run, true))
        end
        result = Atlas::CLI::Doctor.repair(dry_run: dry_run)
        @audit.record!(action: "system.doctor_repair", payload: { dry_run: dry_run, count: result[:plan].size })
        json(200, result)
      rescue StandardError => e
        json(500, { error: e.message })
      end

      def mcp_apps_index
        apps = discover_mcp_apps
        json(200, { apps: apps })
      end

      def mcp_app_show(name)
        app = discover_mcp_apps.find { |a| a[:name].to_s == name.to_s }
        return json(404, { error: "not found" }) unless app

        json(200, app)
      end

      def discover_mcp_apps
        path = File.join(Dir.pwd, "config/mcp.yml")
        return default_mcp_apps unless File.file?(path)

        require "yaml"
        cfg = YAML.safe_load_file(path) || {}
        servers = cfg["servers"] || cfg["mcp"] || {}
        Array(servers).filter_map do |entry|
          entry = entry.transform_keys(&:to_s) if entry.is_a?(Hash)
          next unless entry.is_a?(Hash)

          name = (entry["name"] || entry["id"]).to_s
          next if name.empty?

          {
            name: name,
            title: entry["title"] || name,
            ui_url: entry["ui_url"] || entry.dig("app", "url"),
            sandboxed: true,
            description: entry["description"].to_s
          }
        end
      rescue StandardError
        default_mcp_apps
      end

      def default_mcp_apps
        [
          {
            name: "hello",
            title: "Hello MCP App",
            ui_url: "/app/mcp-apps/hello.html",
            sandboxed: true,
            description: "Stub interactive MCP App (EPIC-64)"
          }
        ]
      end

      def audit_index
        json(200, { events: @audit.list })
      end

      def system_reload(request)
        body = parse_json(request)
        kind = (body["kind"] || body[:kind] || "config").to_s
        if %w[config privacy all].include?(kind)
          @privacy_store&.reload!
          Atlas::Runtime::PreLlmRedaction.reset_store!
          Atlas::Runtime::PreLlmRedaction.configure_store!(@privacy_store) if @privacy_store
        end
        @audit.record!(action: "system.reload", payload: { kind: kind })
        json(200, { ok: true, kind: kind })
      end

      def privacy_get
        store = ensure_privacy_store!
        cfg = store.config
        json(200, {
               enabled: cfg[:enabled],
               store: cfg[:store],
               default_replacement: cfg[:default_replacement],
               profile: cfg[:profile],
               rules: cfg[:rules],
               file_path: store.file_path,
               backend: store.store_backend
             })
      end

      def privacy_put(request)
        store = ensure_privacy_store!
        body = parse_json(request)
        data = body["data"] || body[:data] || body
        saved = store.save!(data)
        Atlas::Runtime::PreLlmRedaction.configure_store!(store.reload!)
        @audit.record!(
          action: "privacy.put",
          payload: {
            store: saved[:store],
            rules: Array(saved[:rules]).size,
            profile: !store.profile.empty?
          }
        )
        json(200, { ok: true, store: saved[:store], rules: Array(saved[:rules]).size })
      end

      def privacy_preview(request)
        store = ensure_privacy_store!
        body = parse_json(request)
        text = (body["text"] || body[:text] || "").to_s
        json(200, { text: text, redacted: store.preview(text) })
      end

      def ensure_privacy_store!
        @privacy_store ||= build_privacy_store
        raise "privacy store unavailable" unless @privacy_store

        @privacy_store
      end

      def gateway_status
        require "atlas/gateway"
        path = File.join(@config_root, "config/gateway/discord.yml")
        config_present = File.file?(path)
        discord = load_discord_gateway_config(path)

        token_env = (discord[:token_env] || discord["token_env"] || "DISCORD_BOT_TOKEN").to_s
        allowed_users = Array(discord[:allowed_users] || discord["allowed_users"]).map(&:to_s)
        pairing_enabled = if discord.key?(:pairing_enabled) || discord.key?("pairing_enabled")
                            !!discord.fetch(:pairing_enabled) { discord["pairing_enabled"] }
                          else
                            true
                          end

        json(200, {
               surface: "discord",
               channel: "discord",
               config_path: path,
               config_present: config_present,
               token_env: token_env,
               token_configured: !ENV[token_env].to_s.empty?,
               application_id_configured: !ENV["DISCORD_APPLICATION_ID"].to_s.empty?,
               notify_channel: ENV["DISCORD_NOTIFY_CHANNEL"],
               allowed_users: allowed_users,
               allowed_users_count: allowed_users.size,
               pairing_enabled: pairing_enabled,
               pairing_code: discord[:pairing_code] || discord["pairing_code"] || "ATLAS-PAIR",
               worker_script: discord[:worker_script] || discord["worker_script"],
               agent_bindings: discord_agent_bindings,
               service_channels: discord_service_channels,
               web_chat: !@chat_bridge.nil?
             })
      end

      def load_discord_gateway_config(path)
        return {} unless File.file?(path)

        Atlas::Gateway::ConfigLoader.new(config_root: @config_root).load.then do |cfg|
          {
            token_env: cfg.token_env,
            allowed_users: cfg.allowed_users,
            pairing_enabled: cfg.pairing_enabled,
            pairing_code: cfg.pairing_code,
            worker_script: cfg.worker_script
          }
        end
      rescue Atlas::Gateway::Error, StandardError
        raw = YAML.safe_load_file(path) || {}
        raw.dig("gateway", "discord") || raw["discord"] || raw
      end

      def discord_agent_bindings
        agent_registry.list.flat_map do |agent|
          agent.bindings.select { |b| b.surface.to_s == "discord" }.map do |binding|
            {
              agent_id: agent.id,
              agent_name: agent.name,
              role: agent.role,
              team: agent.team,
              enabled: agent.enabled,
              channel_id: binding.channel_id
            }
          end
        end
      rescue StandardError
        []
      end

      def discord_service_channels
        services = if @boot&.org_registry
                     @boot.org_registry.list.map do |svc|
                       {
                         id: svc.id,
                         team: svc.team,
                         orchestrator_role: svc.orchestrator_role,
                         discord_channels: Array(svc.discord_channels)
                       }
                     end
                   else
                     path = File.join(@config_root, "config/org.yml")
                     data = File.file?(path) ? (YAML.safe_load_file(path) || {}) : {}
                     Array(data.dig("org", "services") || data["services"]).map do |row|
                       {
                         id: row["id"] || row[:id],
                         team: row["team"] || row[:team],
                         orchestrator_role: row["orchestrator_role"] || row[:orchestrator_role],
                         discord_channels: Array(row["discord_channels"] || row[:discord_channels])
                       }
                     end
                   end

        services.flat_map do |svc|
          Array(svc[:discord_channels] || svc["discord_channels"]).map do |channel_id|
            {
              service_id: svc[:id] || svc["id"],
              team: svc[:team] || svc["team"],
              orchestrator_role: svc[:orchestrator_role] || svc["orchestrator_role"],
              channel_id: channel_id.to_s
            }
          end
        end
      rescue StandardError
        []
      end

      # --- Config ---

      def config_get(name)
        path = config_path(name)
        return json(404, { error: "missing #{name}" }) unless File.file?(path)

        data = YAML.safe_load_file(path)
        json(200, { name: name, path: path, data: data })
      end

      def config_put(name, request)
        path = config_path(name)
        body = parse_json(request)
        data = body["data"] || body[:data] || body
        File.write(path, YAML.dump(data))
        @audit.record!(action: "config.put", resource: name)
        json(200, { ok: true, name: name })
      end

      def config_path(name)
        case name
        when "org" then File.join(@config_root, "config/org.yml")
        when "atlas" then File.join(@config_root, "config/atlas.yml")
        when "policy" then File.join(@config_root, "config/policy.yml")
        when "guardrails" then File.join(@config_root, "config/guardrails.yml")
        when "hooks" then File.join(@config_root, "config/hooks.yml")
        when "router" then File.join(@config_root, "config/router.yml")
        when "llm" then File.join(@config_root, "config/llm.yml")
        else File.join(@config_root, "config/#{name}.yml")
        end
      end

      # --- Improve / REX ---

      def improve_list(request)
        require "atlas/supervisor"
        status = request.params["status"]
        rows = Atlas::Supervisor::ImprovementProposalStore.new(@db).list(status: status)
        json(200, { proposals: rows })
      end

      def improve_show(id)
        require "atlas/supervisor"
        row = Atlas::Supervisor::ImprovementProposalStore.new(@db).find(id)
        return json(404, { error: "not found" }) unless row

        json(200, row)
      end

      def improve_metrics(session_id)
        session_metrics(session_id)
      end

      def improve_analyze(session_id)
        ensure_event_store!
        require "atlas/supervisor"
        require "atlas/runtime"
        metrics_result = Atlas::Runtime::SessionMetricsAggregator.new(event_store: @event_store).call(session_id: session_id)
        return json(422, { error: metrics_result.failure.message }) if metrics_result.failure?

        store = Atlas::Supervisor::ImprovementProposalStore.new(@db)
        result = Atlas::Supervisor::ImprovementAdvisor.new(store: store).call(metrics: metrics_result.value!)
        return json(422, { error: result.failure.message }) if result.failure?

        @audit.record!(action: "improve.analyze", resource: session_id)
        json(200, result.value!)
      end

      def improve_apply(id)
        require "atlas/supervisor"
        store = Atlas::Supervisor::ImprovementProposalStore.new(@db)
        result = Atlas::Supervisor::ApplyProposal.new(store: store, config_root: @config_root).call(proposal_id: id)
        return json(422, { error: result.failure.message }) if result.failure?

        @audit.record!(action: "improve.apply", resource: id)
        json(200, result.value!)
      end

      def improve_reject(id)
        require "atlas/supervisor"
        store = Atlas::Supervisor::ImprovementProposalStore.new(@db)
        result = Atlas::Supervisor::ApplyProposal.new(store: store).reject(proposal_id: id)
        return json(422, { error: result.failure.message }) if result.failure?

        @audit.record!(action: "improve.reject", resource: id)
        json(200, result.value!)
      end

      def rex_list
        dir = File.join(@config_root, "docs/rex")
        files = Dir.glob(File.join(dir, "*.md")).map { |f| File.basename(f) }
        json(200, { reports: files })
      end

      def rex_run(request)
        body = parse_json(request)
        dry_run = body.fetch("dry_run", body.fetch(:dry_run, true))
        require "atlas/supervisor"
        result = Atlas::Supervisor::RunWeeklyRex.new(db: @db, repo_root: @config_root).call(dry_run: dry_run)
        @audit.record!(action: "rex.weekly", payload: { dry_run: dry_run })
        return json(422, { error: result.failure.message }) if result.failure?

        json(200, result.value!)
      rescue StandardError => e
        json(500, { error: e.message })
      end

      # --- Chat ---

      def ensure_chat!
        return @chat_bridge if @chat_bridge

        require_relative "chat_bridge"
        @chat_bridge = ChatBridge.new(config_root: @config_root, event_store: @event_store, db: @db)
      end

      def conversation_store
        ensure_chat!
        @chat_bridge.conversation_store
      end

      def chat_threads(request)
        store = conversation_store
        raw_status = request.params["status"]
        status = case raw_status
                 when nil, "", "all" then nil
                 else raw_status
                 end
        threads = store.list_threads(
          surface: request.params["surface"],
          channel_id: request.params["channel_id"],
          user_id: request.params["user_id"],
          team: request.params["team"],
          role: request.params["role"],
          category: request.params["category"],
          status: status
        )
        by_category = threads.group_by { |t| t[:category].to_s.strip.empty? ? "Uncategorized" : t[:category] }
        categories = by_category.keys.reject { |k| k == "Uncategorized" }.sort +
                     (by_category.key?("Uncategorized") ? ["Uncategorized"] : [])
        grouped = threads.group_by { |t| t[:channel_id] }
        json(200, {
               threads: threads,
               categories: categories,
               by_category: by_category,
               by_channel: grouped.transform_values { |list| list.group_by { |t| [t[:team], t[:role]].compact.join("/") } }
             })
      end

      def chat_thread_show(thread_id)
        store = conversation_store
        thread = store.get_thread(thread_id)
        return json(404, { error: "not found" }) unless thread

        json(200, {
               thread: thread,
               messages: store.list_messages(thread_id),
               artifacts: store.list_artifacts(thread_id)
             })
      end

      def chat_thread_create(request)
        body = parse_json(request)
        store = conversation_store
        surface = body["surface"] || "web"
        user_id = body["user_id"] || "web-operator"
        channel_id = body["channel_id"] || "web-default"
        agent_id = body["agent_id"] || body[:agent_id]
        team = body["team"]
        role = body["role"]
        model = body["model"] || body[:model]
        memory_scope = nil

        if agent_id
          result = agent_registry.find(agent_id)
          if result.success?
            agent = result.value!
            team ||= agent.team
            role ||= agent.role
            model ||= agent.model
            memory_scope = agent.memory_scope
            channel_id = "web-agent-#{agent.id}" if channel_id.to_s == "web-default" || channel_id.to_s.empty?
            ensure_agent_web_binding!(agent, channel_id)
          end
        end

        if body["force_new"]
          active = store.list_threads(surface: surface, user_id: user_id, channel_id: channel_id).first
          store.archive_thread!(active[:id]) if active
        end
        thread = store.find_or_create_thread!(
          surface: surface,
          user_id: user_id,
          channel_id: channel_id,
          team: team,
          role: role,
          model: model,
          title: body["title"] || "New chat",
          category: body["category"] || body[:category]
        )

        if @chat_bridge && (team || role || agent_id)
          @chat_bridge.session_registry.set_owner!(
            user_id: user_id,
            team: team.to_s,
            role: role.to_s,
            agent_id: agent_id,
            memory_scope: memory_scope
          )
        end

        @audit.record!(action: "chat.thread.create", resource: thread[:id])
        json(201, { thread: thread, agent_id: agent_id })
      end

      def ensure_agent_web_binding!(agent, channel_id)
        return if agent.bound_to?(surface: "web", channel_id: channel_id)

        bindings = agent.bindings.map(&:to_h)
        bindings << { "surface" => "web", "channel_id" => channel_id.to_s, "meta" => { "auto" => true } }
        agent_registry.update!(agent.id, "bindings" => bindings)
      rescue StandardError
        nil
      end

      def chat_thread_message(thread_id, request)
        body = parse_json(request)
        content = body["content"] || body[:content]
        return json(400, { error: "content required" }) if content.to_s.strip.empty?

        ensure_chat!
        store = conversation_store
        thread = store.get_thread(thread_id)
        return json(404, { error: "not found" }) unless thread

        patch = {}
        patch[:team] = body["team"] if body.key?("team")
        patch[:role] = body["role"] if body.key?("role")
        thread = store.update_thread!(thread_id, **patch) if patch.any?

        result = @chat_bridge.post_message(
          content: content,
          channel_id: thread[:channel_id],
          thread_id: thread_id,
          user_id: thread[:external_user_id]
        )
        json(202, result)
      end

      def chat_thread_compress(thread_id)
        ensure_chat!
        result = @chat_bridge.compress_thread(thread_id)
        return json(422, { error: result.failure.message }) if result.failure?

        @audit.record!(action: "chat.compress", resource: thread_id)
        json(200, result.value!)
      end

      def chat_thread_delete(thread_id)
        store = conversation_store
        deleted = store.delete_thread!(thread_id)
        return json(404, { error: "not found" }) unless deleted

        @audit.record!(action: "chat.thread.delete", resource: thread_id)
        json(200, { deleted: thread_id })
      end

      def chat_thread_update(thread_id, request)
        store = conversation_store
        thread = store.get_thread(thread_id)
        return json(404, { error: "not found" }) unless thread

        body = parse_json(request)
        patch = {}
        patch[:title] = body["title"] if body.key?("title")
        patch[:category] = body["category"] if body.key?("category")
        patch[:team] = body["team"] if body.key?("team")
        patch[:role] = body["role"] if body.key?("role")
        patch[:model] = body["model"] if body.key?("model")
        patch[:status] = body["status"] if body.key?("status")
        updated = patch.any? ? store.update_thread!(thread_id, **patch) : thread
        @audit.record!(action: "chat.thread.update", resource: thread_id, payload: patch)
        json(200, { thread: updated })
      end

      def chat_thread_artifact(thread_id, request)
        body = parse_json(request)
        kind = body["kind"] || body[:kind] || "bookmark"
        store = conversation_store
        artifact = store.attach_artifact!(
          thread_id: thread_id,
          kind: kind,
          payload: body["payload"] || body[:payload] || {},
          anchor_message_id: body["anchor_message_id"] || body[:anchor_message_id]
        )
        @audit.record!(action: "chat.artifact", resource: thread_id, payload: { kind: kind })
        json(201, { artifact: artifact })
      end

      def chat_post(request)
        ensure_chat!
        body = parse_json(request)
        content = body["content"] || body[:content]
        return json(400, { error: "content required" }) if content.to_s.strip.empty?

        channel_id = body["channel_id"] || body[:channel_id] || "web-default"
        result = @chat_bridge.post_message(content: content, channel_id: channel_id)
        @audit.record!(action: "chat.message", resource: channel_id)
        json(202, result)
      end

      def chat_messages(request)
        ensure_chat!
        channel_id = request.params["channel_id"] || "web-default"
        json(200, {
               channel_id: channel_id,
               session_id: @chat_bridge.session_id_for,
               messages: @chat_bridge.messages(channel_id: channel_id)
             })
      end

      def chat_stream(request)
        ensure_chat!
        channel_id = request.params["channel_id"] || "web-default"
        queue = Queue.new
        @chat_bridge.adapter.on_message(channel_id) { |msg| queue << msg }
        body = Enumerator.new do |y|
          y << "retry: 1000\n\n"
          y << "data: #{JSON.generate({ type: "hello", channel_id: channel_id })}\n\n"
          loop do
            begin
              msg = queue.pop(true)
              y << "data: #{JSON.generate(msg)}\n\n"
            rescue ThreadError
              sleep 0.25
              y << ": keepalive\n\n"
            end
          end
        end
        [200, {
          "content-type" => "text/event-stream",
          "cache-control" => "no-cache",
          "connection" => "keep-alive",
          "x-accel-buffering" => "no"
        }, body]
      end

      # --- Memory / swarm / export ---

      def memory_search(request)
        query = request.params["q"].to_s
        return json(400, { error: "q required" }) if query.empty?

        require "atlas/memory"
        store = begin
          Atlas::Memory::SequelMemoryStore.new(@db)
        rescue StandardError
          Atlas::Memory::InMemoryStore.new
        end
        hits = store.recall(query: query, scope: request.params["scope"] || "project:default", limit: 20)
        json(200, { hits: hits })
      rescue StandardError => e
        json(500, { error: e.message })
      end

      def memory_wiki(request)
        require "atlas/memory"
        scope = (request.params["scope"] || "project").to_s
        scope_id = (request.params["scope_id"] || request.params["project_id"] || "default").to_s
        store = begin
          Atlas::Memory::SequelMemoryStore.new(@db)
        rescue StandardError
          Atlas::Memory::InMemoryStore.new
        end
        wiki = Atlas::Memory::ProjectMemoryWiki.new(store: store)
        write = request.params["write"].to_s != "0"
        result = if write
                   wiki.call(scope: scope, scope_id: scope_id)
                 else
                   wiki.read(scope: scope, scope_id: scope_id)
                 end
        return json(400, { error: result.failure.message }) if result.failure?

        json(200, result.value!)
      rescue StandardError => e
        json(500, { error: e.message })
      end

      def memories_decisions(request)
        project_id = request.params["project_id"] || "agentai"
        q = request.params["q"].to_s
        list = if q.empty?
                 @decisions_repo.list(project_id: project_id)
               else
                 @decisions_repo.search(project_id: project_id, query: q)
               end
        json(200, { decisions: list })
      rescue StandardError => e
        json(200, { decisions: [], error: e.message })
      end

      def memory_retain(request)
        body = parse_json(request)
        require "atlas/memory"
        store = begin
          Atlas::Memory::SequelMemoryStore.new(@db)
        rescue StandardError
          Atlas::Memory::InMemoryStore.new
        end
        id = store.retain(
          content: body["content"] || body[:content],
          scope: body["scope"] || body[:scope] || "project:default",
          cognitive_type: body["cognitive_type"] || body[:cognitive_type] || "world",
          metadata: { kind: body["kind"] || body[:kind] || "note" }
        )
        @audit.record!(action: "memory.retain", resource: id.is_a?(Hash) ? id[:id].to_s : id.to_s)
        json(201, id.is_a?(Hash) ? id : { id: id })
      rescue StandardError => e
        json(500, { error: e.message })
      end

      def swarm_status
        require "atlas/swarm"
        status = Atlas::Swarm::SwarmStatus.new(@db).call
        json(200, status)
      rescue LoadError
        json(200, { agents: [], available: false })
      rescue StandardError => e
        json(200, { agents: [], available: false, error: e.message })
      end

      def export_trajectories(request)
        body = parse_json(request)
        mission_id = body["mission_id"] || body[:mission_id]
        return json(400, { error: "mission_id required" }) unless mission_id

        @audit.record!(action: "export.trajectories", resource: mission_id)
        json(200, { ok: true, mission_id: mission_id, hint: "use atlas export trajectories for full JSONL" })
      end

      # --- helpers ---

      def serialize_mission(mission)
        {
          id: mission.id.to_s,
          team_id: mission.team_id,
          workflow_id: mission.respond_to?(:workflow_id) ? mission.workflow_id : nil,
          objective: mission.objective,
          status: mission.status.to_s,
          updated_at: mission.respond_to?(:updated_at) && mission.updated_at ? mission.updated_at.iso8601 : nil
        }
      end

      def parse_json(request)
        raw = request.body.read
        return {} if raw.nil? || raw.empty?

        JSON.parse(raw)
      rescue JSON::ParserError
        {}
      end

      def json(status, payload)
        [status, { "content-type" => "application/json" }, [JSON.generate(payload)]]
      end

      def html(status, body)
        [status, { "content-type" => "text/html; charset=utf-8" }, [body]]
      end
    end
  end
end
