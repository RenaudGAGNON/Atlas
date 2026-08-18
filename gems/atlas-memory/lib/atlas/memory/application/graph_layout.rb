# frozen_string_literal: true

module Atlas
  module Memory
    class GraphLayout
      WIDTH = 960
      ROWS = {
        "project" => 70,
        "decision" => 220,
        "option" => 390
      }.freeze

      def initialize(nodes:)
        @positions = {}
        place(nodes)
      end

      def position(node_id)
        @positions[node_id.to_s]
      end

      private

      def place(nodes)
        grouped = Array(nodes).group_by { |node| node[:type].to_s }
        ROWS.each { |type, row_y| place_row(grouped.delete(type) || [], row_y: row_y) }
        place_row(grouped.values.flatten, row_y: 500)
      end

      def place_row(nodes, row_y:)
        return if nodes.empty?

        spacing = WIDTH / (nodes.size + 1)
        nodes.each_with_index do |node, index|
          @positions[node[:id].to_s] = { x: spacing * (index + 1), y: row_y }
        end
      end
    end
  end
end
