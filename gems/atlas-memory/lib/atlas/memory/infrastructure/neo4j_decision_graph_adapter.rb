# frozen_string_literal: true

module Atlas
  module Memory
    class Neo4jDecisionGraphAdapter
      include Atlas::Ports::DecisionGraphStore

      def initialize(driver:, cypher_builder: DecisionGraphCypher)
        @driver = driver
        @cypher_builder = cypher_builder
      end

      def available?
        @driver.ping
      end

      def sync_decision(decision:)
        @cypher_builder.sync_decision(decision).each do |statement|
          @driver.run(statement[:cypher], statement[:params])
        end
        true
      rescue StandardError
        false
      end

      def query_rationale(project_id:, query:, limit: 10)
        statement = @cypher_builder.query_rationale(project_id: project_id, query: query, limit: limit)
        rows = @driver.run(statement[:cypher], statement[:params])
        rows.map { |row| map_query_row(row) }
      end

      def export_graph(project_id:)
        statement = @cypher_builder.export_graph(project_id: project_id)
        rows = @driver.run(statement[:cypher], statement[:params])
        GraphExportMapper.new(project_id: project_id, rows: rows).call
      rescue StandardError
        { nodes: [], edges: [], source: :unavailable }
      end

      private

      def map_query_row(row)
        values = row["row"] || row[:row] || []
        rejected = values[3] || []
        {
          id: values[0],
          summary: values[1],
          rationale: values[2],
          rejected: Array(rejected).map do |entry|
            next unless entry.is_a?(Hash)

            {
              option: entry["option"] || entry[:option],
              reason: entry["reason"] || entry[:reason]
            }
          end.compact,
          source: :neo4j
        }
      end
    end
  end
end
