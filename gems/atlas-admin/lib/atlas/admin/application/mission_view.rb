# frozen_string_literal: true

require "cgi"
require "json"

module Atlas
  module Admin
    class MissionView
      def call(mission:, blackboard:, step_summary:)
        html = render_html(mission: mission, blackboard: blackboard, step_summary: step_summary)
        Atlas::Response.web_view(html_or_path: html)
      end

      private

      def render_html(mission:, blackboard:, step_summary:)
        <<~HTML
          <!DOCTYPE html>
          <html lang="en"><head><meta charset="utf-8"><title>Mission #{escape(mission.id)}</title></head>
          <body>
            <h1>Mission #{escape(mission.id)}</h1>
            <p>status: #{escape(mission.status)} · team: #{escape(mission.team_id)}</p>
            <p>#{escape(mission.objective)}</p>
            <h2>Steps</h2>
            <table border="1" cellpadding="6">
              <thead><tr><th>step</th><th>type</th><th>status</th><th>attempt</th></tr></thead>
              <tbody>#{step_rows(step_summary)}</tbody>
            </table>
            <h2>Blackboard</h2>
            <pre>#{escape(JSON.pretty_generate(blackboard))}</pre>
          </body></html>
        HTML
      end

      def step_rows(step_summary)
        rows = Array(step_summary)
        return "<tr><td colspan=\"4\">none</td></tr>" if rows.empty?

        rows.map { |step| step_row(step) }.join
      end

      def step_row(step)
        "<tr><td>#{field(step, :step_id)}</td>" \
          "<td>#{field(step, :step_type)}</td>" \
          "<td>#{field(step, :status)}</td>" \
          "<td>#{field(step, :attempt)}</td></tr>"
      end

      def field(step, key)
        escape(step[key] || step[key.to_s])
      end

      def escape(value)
        CGI.escapeHTML(value.to_s)
      end
    end
  end
end
