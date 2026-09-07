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
        now = Time.now
        row = {
          id: request_id,
          action: action.to_s,
          action_digest: digest,
          context: encode_json(context),
          status: "pending",
          created_at: now,
          expires_at: now + @ttl
        }
        @db[:approval_requests].insert(row)
        { approved: false, request_id: request_id, pending: true, action_digest: digest }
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
