# frozen_string_literal: true

module Atlas
  module Memory
    module DecisionGraphCypher
      module_function

      def sync_decision(decision)
        project_id = decision[:project_id].to_s
        decision_id = decision[:id].to_s
        chosen = normalize_chosen(decision[:chosen])
        rejected = normalize_rejected(decision[:rejected])

        statements = [
          {
            cypher: squash(<<~CYPHER),
              MERGE (p:Project {id: $project_id})
              MERGE (d:Decision {id: $decision_id})
              SET d.summary = $summary,
                  d.rationale = $rationale,
                  d.author = $author,
                  d.created_at = $created_at
              MERGE (d)-[:IN_PROJECT]->(p)
            CYPHER
            params: {
              project_id: project_id,
              decision_id: decision_id,
              summary: decision[:summary].to_s,
              rationale: decision[:rationale],
              author: decision[:author],
              created_at: decision[:created_at]&.utc&.iso8601
            }
          }
        ]

        chosen.each do |option|
          statements << chose_option_statement(decision_id, option)
        end

        rejected.each do |entry|
          statements << rejected_option_statement(decision_id, entry)
        end

        statements
      end

      def export_graph(project_id:)
        {
          cypher: squash(<<~CYPHER),
            MATCH (p:Project {id: $project_id})<-[:IN_PROJECT]-(d:Decision)
            OPTIONAL MATCH (d)-[rel]->(o:Option)
            RETURN d.id AS id,
                   d.summary AS summary,
                   d.rationale AS rationale,
                   type(rel) AS rel_type,
                   o.key AS option_key,
                   o.label AS option_label,
                   rel.reason AS reason
          CYPHER
          params: { project_id: project_id.to_s }
        }
      end

      def query_rationale(project_id:, query:, limit:)
        terms = query.to_s.strip.split(/\s+/).reject(&:empty?)
        term = terms.first || query.to_s.strip

        {
          cypher: squash(<<~CYPHER),
            MATCH (p:Project {id: $project_id})<-[:IN_PROJECT]-(d:Decision)
            WHERE toLower(d.summary) CONTAINS toLower($term)
               OR toLower(coalesce(d.rationale, '')) CONTAINS toLower($term)
            OPTIONAL MATCH (d)-[r:REJECTED]->(o:Option)
            RETURN d.id AS id,
                   d.summary AS summary,
                   d.rationale AS rationale,
                   collect({option: o.label, reason: r.reason}) AS rejected
            ORDER BY d.created_at DESC
            LIMIT $limit
          CYPHER
          params: {
            project_id: project_id.to_s,
            term: term,
            limit: limit
          }
        }
      end

      def normalize_chosen(chosen)
        case chosen
        when Hash
          chosen.map { |key, value| { key: key.to_s, label: value.to_s } }
        when Array
          chosen.map { |value| { key: value.to_s, label: value.to_s } }
        else
          [{ key: "chosen", label: chosen.to_s }]
        end
      end

      def normalize_rejected(rejected)
        Array(rejected).map do |entry|
          case entry
          when Hash
            option = entry["option"] || entry[:option] || entry["key"] || entry[:key] || "unknown"
            reason = entry["reason"] || entry[:reason]
            { option: option.to_s, reason: reason }
          else
            { option: entry.to_s, reason: nil }
          end
        end
      end

      def chose_option_statement(decision_id, option)
        {
          cypher: squash(<<~CYPHER),
            MATCH (d:Decision {id: $decision_id})
            MERGE (o:Option {key: $option_key})
            SET o.label = $option_label
            MERGE (d)-[:CHOSE]->(o)
          CYPHER
          params: {
            decision_id: decision_id,
            option_key: option[:key],
            option_label: option[:label]
          }
        }
      end

      def rejected_option_statement(decision_id, entry)
        {
          cypher: squash(<<~CYPHER),
            MATCH (d:Decision {id: $decision_id})
            MERGE (o:Option {key: $option_key})
            SET o.label = $option_label
            MERGE (d)-[r:REJECTED]->(o)
            SET r.reason = $reason
          CYPHER
          params: {
            decision_id: decision_id,
            option_key: entry[:option],
            option_label: entry[:option],
            reason: entry[:reason]
          }
        }
      end

      def squash(text)
        text.gsub(/\s+/, " ").strip
      end

      private_class_method :normalize_chosen, :normalize_rejected, :chose_option_statement, :rejected_option_statement, :squash
    end
  end
end
