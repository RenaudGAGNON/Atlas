# frozen_string_literal: true

require "sequel"

module Atlas
  module Runtime
    module SequelSupport
      module_function

      def enable_postgres_json!(db)
        return unless db.respond_to?(:database_type) && db.database_type == :postgres
        return if Sequel.respond_to?(:pg_jsonb)

        require "sequel/extensions/pg_json"
        db.extension :pg_json
      rescue LoadError => e
        warn "[atlas] sequel pg_json unavailable: #{e.message}"
      end
    end
  end
end
