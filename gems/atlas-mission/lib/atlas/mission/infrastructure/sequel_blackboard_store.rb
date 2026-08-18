# frozen_string_literal: true

module Atlas
  module Mission
    class SequelBlackboardStore
      include Atlas::Ports::BlackboardStore

      TABLE = :blackboard_entries

      def initialize(db)
        @db = db
      end

      def read(mission_id:, section:, key:)
        row = @db[TABLE][mission_id: mission_id.to_s, section: section.to_s, key: key.to_s]
        return nil unless row

        BlackboardEntry.new(
          mission_id: mission_id,
          section: row[:section],
          key: row[:key],
          value: decode_json(row[:value]),
          version: row[:version],
          updated_at: row[:updated_at]
        )
      end

      def write(mission_id:, section:, key:, value:, expected_version: nil)
        section = section.to_s
        key = key.to_s
        now = Time.now.utc
        existing = @db[TABLE][mission_id: mission_id.to_s, section: section, key: key]

        if existing
          if expected_version && existing[:version] != expected_version.to_i
            raise ConflictError,
                  "blackboard version conflict for #{section}.#{key}: " \
                  "expected #{expected_version}, got #{existing[:version]}"
          end

          new_version = existing[:version] + 1
          @db[TABLE].where(id: existing[:id]).update(
            value: encode_json(value),
            version: new_version,
            updated_at: now
          )
          new_version
        else
          if expected_version && expected_version.to_i != 0
            raise ConflictError,
                  "blackboard entry #{section}.#{key} does not exist (expected version #{expected_version})"
          end

          @db[TABLE].insert(
            mission_id: mission_id.to_s,
            section: section,
            key: key,
            value: encode_json(value),
            version: 1,
            updated_at: now
          )
          1
        end
      end

      def list_keys(mission_id:, section: nil)
        ds = @db[TABLE].where(mission_id: mission_id.to_s)
        ds = ds.where(section: section.to_s) if section
        ds.select(:section, :key).all.map { |row| "#{row[:section]}.#{row[:key]}" }
      end

      def snapshot(mission_id:)
        rows = @db[TABLE].where(mission_id: mission_id.to_s).all
        rows.each_with_object({}) do |row, acc|
          acc[row[:section]] ||= {}
          acc[row[:section]][row[:key]] = {
            "value" => decode_json(row[:value]),
            "version" => row[:version]
          }
        end
      end

      def restore_snapshot!(mission_id:, snapshot:)
        @db[TABLE].where(mission_id: mission_id.to_s).delete
        now = Time.now.utc

        snapshot.each do |section, entries|
          entries.each do |key, meta|
            data = meta.is_a?(Hash) && meta.key?("value") ? meta : { "value" => meta, "version" => 1 }
            @db[TABLE].insert(
              mission_id: mission_id.to_s,
              section: section.to_s,
              key: key.to_s,
              value: encode_json(data["value"]),
              version: data.fetch("version", 1),
              updated_at: now
            )
          end
        end
      end

      private

      def encode_json(value)
        if @db.database_type == :postgres
          Sequel.pg_jsonb(value)
        else
          value.to_json
        end
      end

      def decode_json(value)
        case value
        when String
          JSON.parse(value)
        else
          value
        end
      end
    end
  end
end
