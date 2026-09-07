# frozen_string_literal: true

module Atlas
  module Memory
    module DecisionGraphFactory
      module_function

      def build(uri: ENV["NEO4J_URI"], user: ENV.fetch("NEO4J_USER", "neo4j"), password: ENV.fetch("NEO4J_PASSWORD", "atlasdev"))
        return NullDecisionGraphAdapter.new if uri.nil? || uri.strip.empty?

        driver = Neo4jHttpDriver.new(uri: uri, user: user, password: password)
        Neo4jDecisionGraphAdapter.new(driver: driver)
      end
    end
  end
end
