# frozen_string_literal: true

require "json"

module Atlas
  module Swarm
    module JsonColumn
      module_function

      def encode(db, value)
        if db.database_type == :postgres
          Sequel.pg_jsonb(value)
        else
          JSON.generate(value)
        end
      end

      def decode(value)
        case value
        when String
          JSON.parse(value)
        when Hash
          value
        else
          value.nil? ? {} : value
        end
      end

      def decode_array(value)
        decoded = decode(value)
        Array(decoded)
      end
    end
  end
end
