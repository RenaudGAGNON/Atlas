# frozen_string_literal: true

module Atlas
  module Tools
    class SchemaConverter
      INTEGER_KEYS = /offset|limit|count|attempt|id/i

      def self.to_json_schema(dry_schema)
        new(dry_schema).to_json_schema
      end

      def initialize(dry_schema)
        @dry_schema = dry_schema
      end

      def to_json_schema
        {
          type: "object",
          properties: properties,
          required: required_keys
        }
      end

      private

      def properties
        @dry_schema.key_map.to_h do |key|
          [key.name.to_s, { type: infer_type(key.name.to_s) }]
        end
      end

      def required_keys
        @dry_schema.call({}).errors.to_h.keys.map(&:to_s)
      end

      def infer_type(name)
        name.match?(INTEGER_KEYS) ? "integer" : "string"
      end
    end
  end
end
