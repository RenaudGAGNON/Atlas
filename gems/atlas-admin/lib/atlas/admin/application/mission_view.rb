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
        status = escape(mission.status)
        <<~HTML
          <!DOCTYPE html>
          <html lang="en" data-theme="dark">
          <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <meta name="color-scheme" content="dark">
            <title>Mission #{escape(mission.id)}</title>
            <link rel="stylesheet" href="/assets/pico.min.css">
            <link rel="stylesheet" href="/assets/app.css">
            <link rel="stylesheet" href="/assets/standalone.css">
          </head>
          <body class="standalone">
            <header class="standalone-header">
              <a href="/app/#/missions" role="button" class="outline secondary">← Missions</a>
              <strong>Atlas Operator</strong>
            </header>
            <main class="standalone-main container">
              <article>
                <header>
                  <h1>Mission <code>#{escape(mission.id)}</code></h1>
                  <p>
                    <span class="status-pill status-#{status}">#{status}</span>
                    · team: <code>#{escape(mission.team_id)}</code>
                  </p>
                  <p>#{escape(mission.objective)}</p>
                </header>

                <h2>Steps</h2>
                <figure>
                  <table>
                    <thead>
                      <tr><th>step</th><th>type</th><th>status</th><th>attempt</th></tr>
                    </thead>
                    <tbody>#{step_rows(step_summary)}</tbody>
                  </table>
                </figure>

                <h2>Blackboard</h2>
                <pre class="blackboard">#{escape(JSON.pretty_generate(blackboard))}</pre>
              </article>
            </main>
          </body>
          </html>
        HTML
      end

      def step_rows(step_summary)
        rows = Array(step_summary)
        return "<tr><td colspan=\"4\"><em>none</em></td></tr>" if rows.empty?

        rows.map { |step| step_row(step) }.join
      end

      def step_row(step)
        "<tr><td><code>#{field(step, :step_id)}</code></td>" \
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
