# frozen_string_literal: true

require "json"
require "rack"

module Atlas
  module Admin
    class App
      def initialize(db:, graph_store: nil, decisions_repo: nil)
        @db = db
        @mission_repo = Atlas::Mission::MissionRepository.new(db)
        @status = Atlas::Mission::GetMissionStatus.new(db)
        @decisions_repo = decisions_repo || Atlas::Memory::DecisionsRepository.new(db)
        @graph_store = graph_store || Atlas::Memory::DecisionGraphFactory.build
        @graph_pages = GraphPages.new(graph_store: @graph_store, decisions_repo: @decisions_repo)
      end

      def call(env)
        request = Rack::Request.new(env)
        return json(405, { error: "method not allowed" }) unless request.get?

        dispatch(request.path_info)
      end

      private

      def dispatch(path)
        return health if path == "/health"
        return index_page if path == "/" || path.empty?
        return missions_index if path == "/missions"
        return mission_view(::Regexp.last_match(1)) if path.match(%r{\A/missions/([^/]+)/view\z})
        return mission_show(::Regexp.last_match(1)) if path.match(%r{\A/missions/([^/]+)\z})

        graph_route(path) || json(404, { error: "not found" })
      end

      def graph_route(path)
        return html(200, @graph_pages.html(::Regexp.last_match(1))) if path.match(%r{\A/graph/([^/]+)/view\z})
        return json(200, @graph_pages.json(::Regexp.last_match(1))) if path.match(%r{\A/graph/([^/]+)\z})

        nil
      end

      def health
        json(200, { status: "ok", surface: "atlas-admin", bind_hint: "127.0.0.1:3847" })
      end

      def index_page
        html(200, <<~HTML)
          <!DOCTYPE html>
          <html lang="en"><head><meta charset="utf-8"><title>Atlas operator</title></head>
          <body>
            <h1>Atlas operator UI</h1>
            <p>Internal loopback surface — not a Hermes Admin clone.</p>
            <ul>
              <li><a href="/health">/health</a></li>
              <li><a href="/missions">/missions</a></li>
            </ul>
          </body></html>
        HTML
      end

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

      def serialize_mission(mission)
        {
          id: mission.id.to_s,
          team_id: mission.team_id,
          workflow_id: mission.workflow_id,
          objective: mission.objective,
          status: mission.status.to_s,
          updated_at: mission.updated_at.iso8601
        }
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
