# frozen_string_literal: true

require "cgi"

module Atlas
  module Memory
    class RenderDecisionGraphHtml
      WIDTH = 960
      HEIGHT = 540

      def call(project_id:, nodes:, edges:, source:)
        document(project_id: project_id, nodes: nodes, edges: edges, source: source)
      end

      private

      def document(project_id:, nodes:, edges:, source:)
        layout = GraphLayout.new(nodes: nodes)
        <<~HTML
          <!DOCTYPE html>
          <html lang="en">
          <head>
            <meta charset="utf-8">
            <title>Atlas decision graph — #{escape(project_id)}</title>
            #{stylesheet}
          </head>
          <body>
            <h1>Decision graph: #{escape(project_id)}</h1>
            <p class="meta">source: #{escape(source)} — Atlas operator view (not Hermes Admin)</p>
            #{svg(nodes, edges, layout)}
            <ul id="node-labels">
              #{label_items(nodes)}
            </ul>
          </body>
          </html>
        HTML
      end

      def stylesheet
        <<~CSS
          <style>
            body { font-family: sans-serif; margin: 1.5rem; background: #111827; color: #e5e7eb; }
            svg { background: #0b1220; border: 1px solid #1f2937; width: 100%; max-width: #{WIDTH}px; }
            .project { fill: #a855f7; }
            .decision { fill: #3b82f6; }
            .option { fill: #22c55e; }
            .edge { stroke: #6b7280; stroke-width: 1.5; }
            text { fill: #f9fafb; font-size: 12px; }
            .meta { color: #9ca3af; }
          </style>
        CSS
      end

      def svg(nodes, edges, layout)
        lines = edges.map { |edge| edge_line(edge, layout) }.join
        circles = nodes.map { |node| node_mark(node, layout) }.join
        %(<svg viewBox="0 0 #{WIDTH} #{HEIGHT}" role="img">#{lines}#{circles}</svg>)
      end

      def edge_line(edge, layout)
        from = layout.position(edge[:from])
        to = layout.position(edge[:to])
        return "" unless from && to

        %(<line class="edge" x1="#{from[:x]}" y1="#{from[:y]}" x2="#{to[:x]}" y2="#{to[:y]}" />)
      end

      def node_mark(node, layout)
        point = layout.position(node[:id])
        return "" unless point

        label = escape(node[:label])
        type = escape(node[:type] || "decision")
        <<~SVG.gsub(/\s+/, " ").strip
          <g class="node" data-type="#{type}">
            <circle class="#{type}" cx="#{point[:x]}" cy="#{point[:y]}" r="18" />
            <text x="#{point[:x] + 24}" y="#{point[:y] + 4}">#{label}</text>
          </g>
        SVG
      end

      def label_items(nodes)
        Array(nodes).map { |node| "<li>#{escape(node[:label])}</li>" }.join
      end

      def escape(value)
        CGI.escapeHTML(value.to_s)
      end
    end
  end
end
