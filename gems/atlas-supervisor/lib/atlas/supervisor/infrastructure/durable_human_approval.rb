# frozen_string_literal: true

require "digest/sha2"
require "json"
require "securerandom"

module Atlas
  module Supervisor
    class DurableHumanApproval
      include Atlas::Ports::HumanApproval

      def initialize(db, ttl_seconds: 3600)
        @db = db
        @ttl = ttl_seconds
        migrate!
      end

      def request(action:, context: {})
        request_id = SecureRandom.uuid
        ctx = stringify_ctx(context)
        digest = ctx["action_digest"] || Digest::SHA256.hexdigest(
          [
            action.to_s,
            ctx["actor"].to_s,
            ctx["session_id"].to_s,
            ctx["args_digest"].to_s,
            ctx["cwd"].to_s
          ].join("|")
        )
        now = Time.now
        row = {
          id: request_id,
          action: action.to_s,
          action_digest: digest,
          context: encode_json(ctx.merge(
                                 "actor" => ctx["actor"],
                                 "session_id" => ctx["session_id"],
                                 "action_digest" => digest
                               )),
          status: "pending",
          created_at: now,
          expires_at: now + @ttl
        }
        @db[:approval_requests].insert(row)
        {
          approved: false,
          request_id: request_id,
          pending: true,
          action_digest: digest,
          actor: ctx["actor"],
          session_id: ctx["session_id"]
        }
      end

      def verify_execution!(request_id:, action_digest:, context: {})
        row = @db[:approval_requests][id: request_id]
        raise Atlas::Types::ValidationError, "approval not found" unless row
        raise Atlas::Types::ValidationError, "approval not approved" unless row[:status] == "approved"
        raise Atlas::Types::ValidationError, "action digest mismatch" unless row[:action_digest] == action_digest

        stored = decode_json(row[:context])
        ctx = stringify_ctx(context)
        %w[actor session_id].each do |key|
          next if ctx[key].to_s.empty? || stored[key].to_s.empty?
          raise Atlas::Types::ValidationError, "#{key} drift" unless stored[key].to_s == ctx[key].to_s
        end
        if ctx["args_digest"] && stored["args_digest"] && ctx["args_digest"] != stored["args_digest"]
          raise Atlas::Types::ValidationError, "args digest drift"
        end

        true
      end

      def pending?(request_id:)
        row = @db[:approval_requests][id: request_id]
        row && row[:status] == "pending" && !expired?(row)
      end

      def resolve(request_id:, approved:, reason: nil)
        row = @db[:approval_requests][id: request_id]
        return { approved: false, error: "not found" } unless row
        return { approved: false, error: "expired" } if expired?(row)

        status = approved ? "approved" : "denied"
        @db[:approval_requests].where(id: request_id).update(
          status: status,
          reason: reason.to_s,
          resolved_at: Time.now
        )
        { approved: approved, request_id: request_id, reason: reason }
      end

      def list_pending
        @db[:approval_requests]
          .where(status: "pending")
          .order(:created_at)
          .all
          .reject { |row| expired?(row) }
      end

      def approved?(action_digest:)
        !!latest_id(action_digest: action_digest, status: "approved")
      end

      def latest_id(action_digest:, status:)
        @db[:approval_requests]
          .where(action_digest: action_digest.to_s, status: status.to_s)
          .order(Sequel.desc(:created_at))
          .all
          .find { |row| !expired?(row) }
          &.fetch(:id)
      end

      private

      def stringify_ctx(context)
        (context || {}).transform_keys(&:to_s)
      end

      def decode_json(value)
        case value
        when String then JSON.parse(value)
        when Hash then value.transform_keys(&:to_s)
        else {}
        end
      rescue StandardError
        {}
      end

      def expired?(row)
        expires = row[:expires_at]
        return true unless expires

        expires.to_time <= Time.now
      rescue StandardError
        true
      end

      def migrate!
        json_type = @db.database_type == :postgres ? :jsonb : :json
        @db.create_table?(:approval_requests) do
          String :id, primary_key: true, size: 36
          String :action, null: false, text: true
          String :action_digest, null: false, size: 64
          column :context, json_type, null: false, default: "{}"
          String :status, null: false, default: "pending"
          String :reason, text: true
          DateTime :created_at, null: false
          DateTime :expires_at, null: false
          DateTime :resolved_at
        end
      end

      def encode_json(value)
        if @db.database_type == :postgres
          Sequel.pg_jsonb(value)
        else
          value.to_json
        end
      end
    end
  end
end
