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
        digest = context[:action_digest] || context["action_digest"] || Digest::SHA256.hexdigest(action.to_s)
        row = {
          id: request_id,
          action: action.to_s,
          action_digest: digest,
          context: encode_json(context),
          status: "pending",
          created_at: Time.now.utc,
          expires_at: Time.now.utc + @ttl
        }
        @db[:approval_requests].insert(row)
        { approved: false, request_id: request_id, pending: true, action_digest: digest }
      end

      def pending?(request_id:)
        row = @db[:approval_requests][id: request_id]
        row && row[:status] == "pending" && row[:expires_at] > Time.now.utc
      end

      def resolve(request_id:, approved:, reason: nil)
        row = @db[:approval_requests][id: request_id]
        return { approved: false, error: "not found" } unless row
        return { approved: false, error: "expired" } if row[:expires_at] <= Time.now.utc

        status = approved ? "approved" : "denied"
        @db[:approval_requests].where(id: request_id).update(
          status: status,
          reason: reason.to_s,
          resolved_at: Time.now.utc
        )
        { approved: approved, request_id: request_id, reason: reason }
      end

      def verify_execution!(request_id:, action_digest:)
        row = @db[:approval_requests][id: request_id]
        raise Atlas::Types::ValidationError, "approval not found" unless row
        raise Atlas::Types::ValidationError, "approval not approved" unless row[:status] == "approved"
        raise Atlas::Types::ValidationError, "action digest mismatch" unless row[:action_digest] == action_digest

        true
      end

      def list_pending
        @db[:approval_requests]
          .where(status: "pending")
          .where(Sequel.lit("expires_at > ?", Time.now.utc))
          .order(:created_at)
          .all
      end

      private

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
