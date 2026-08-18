# frozen_string_literal: true

module Atlas
  module Tools
    class Definition
      attr_reader :name, :capabilities, :schema, :executor

      def initialize(name)
        @name = name.to_s
        @capabilities = []
        @description_text = ""
      end

      def self.build(name, &)
        definition = new(name)
        definition.instance_eval(&)
        definition
      end

      def description(text = nil)
        return @description_text if text.nil?

        @description_text = text.to_s
      end

      def capability(*caps)
        @capabilities.concat(caps.flatten.map(&:to_s))
      end

      def params(&)
        @schema = Dry::Schema.Params(&)
      end

      def execute(&block)
        @executor = block
      end

      def json_schema
        SchemaConverter.to_json_schema(@schema)
      end

      def llm_definition
        {
          type: "function",
          function: {
            name: name,
            description: description,
            parameters: json_schema
          }
        }
      end
    end
  end
end
