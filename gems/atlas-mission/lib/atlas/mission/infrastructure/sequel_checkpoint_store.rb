# frozen_string_literal: true

module Atlas
  module Mission
    class SequelCheckpointStore
      include Atlas::Ports::CheckpointStore

      TABLE = :mission_checkpoints

      def initialize(db)
        @db = db
      end

      def save(mission_id:, payload:)
        id = @db[TABLE].insert(
          mission_id: mission_id.to_s,
          snapshot: encode_json(payload),
          created_at: Time.now.utc
        )
        build_checkpoint(id, mission_id, payload)
      end

      def load(mission_id:, checkpoint_id:)
        row = @db[TABLE][id: checkpoint_id.to_i, mission_id: mission_id.to_s]
        return nil unless row

        build_checkpoint(row[:id], row[:mission_id], decode_json(row[:snapshot]), row[:created_at])
      end

      def load_by_id(checkpoint_id:)
        row = @db[TABLE][id: checkpoint_id.to_i]
        return nil unless row

        build_checkpoint(row[:id], row[:mission_id], decode_json(row[:snapshot]), row[:created_at])
      end

      def latest(mission_id:)
        row = @db[TABLE].where(mission_id: mission_id.to_s).order(Sequel.desc(:id)).first
        return nil unless row

        build_checkpoint(row[:id], row[:mission_id], decode_json(row[:snapshot]), row[:created_at])
      end

      private

      def build_checkpoint(id, mission_id, snapshot, created_at = Time.now.utc)
        Checkpoint.new(
          id: id,
          mission_id: mission_id,
          snapshot: snapshot.transform_keys(&:to_s),
          created_at: created_at
        )
      end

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
        when Hash
          value.transform_keys(&:to_s)
        else
          value
        end
      end
    end
  end
end
