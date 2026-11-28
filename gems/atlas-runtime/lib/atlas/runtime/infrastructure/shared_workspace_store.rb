# frozen_string_literal: true

require "securerandom"
require "json"
require "time"

module Atlas
  module Runtime
    # Multi-human shared session workspace (EPIC-59) — in-process store for Operator API.
    class SharedWorkspaceStore
      Member = Data.define(:user_id, :role) # owner|editor|viewer

      def initialize(db: nil)
        @db = db
        @mutex = Mutex.new
        @workspaces = {}
        @locks = {}
        migrate!
      end

      def create!(project_slug:, team_id:, owner_id:, session_id: nil)
        id = SecureRandom.uuid
        ws = {
          id: id,
          project_slug: project_slug.to_s,
          team_id: team_id.to_s,
          session_id: (session_id || SecureRandom.uuid).to_s,
          members: [Member.new(user_id: owner_id.to_s, role: "owner")],
          created_at: Time.now.utc.iso8601
        }
        @mutex.synchronize { @workspaces[id] = ws }
        persist!(ws)
        ws
      end

      def find(id)
        @mutex.synchronize { @workspaces[id.to_s] || load_row(id) }
      end

      def find_by_session(session_id)
        sid = session_id.to_s
        return nil if sid.empty?

        @mutex.synchronize do
          hit = @workspaces.values.find { |w| w[:session_id].to_s == sid }
          return hit if hit
        end
        return nil unless @db

        row = @db[:shared_workspaces][session_id: sid]
        row ? load_row(row[:id]) : nil
      end

      def list
        if @db
          @db[:shared_workspaces].select_map(:id).each { |id| load_row(id) }
        end
        @mutex.synchronize { @workspaces.values.dup }
      end

      def handoff!(workspace_id:, to_user:, from_user: nil)
        ws = find(workspace_id)
        raise Atlas::Types::NotFoundError, "workspace not found" unless ws

        @mutex.synchronize do
          members = ws[:members].map do |m|
            m = Member.new(user_id: m.user_id, role: "editor") if m.role == "owner"
            m
          end
          unless members.any? { |m| m.user_id == to_user.to_s }
            members << Member.new(user_id: to_user.to_s, role: "owner")
          end
          members = members.map do |m|
            m.user_id == to_user.to_s ? Member.new(user_id: m.user_id, role: "owner") : m
          end
          ws[:members] = members
          ws[:handoff_at] = Time.now.utc.iso8601
          ws[:handoff_from] = from_user.to_s
          persist!(ws)
          ws
        end
      end

      def acquire_turn!(workspace_id:, user_id:, ttl: 30)
        @mutex.synchronize do
          lock = @locks[workspace_id.to_s]
          if lock && lock[:expires_at] > Time.now.utc && lock[:user_id] != user_id.to_s
            return { ok: false, holder: lock[:user_id], reason: "turn locked" }
          end

          @locks[workspace_id.to_s] = {
            user_id: user_id.to_s,
            expires_at: Time.now.utc + ttl
          }
          { ok: true, user_id: user_id.to_s, expires_at: @locks[workspace_id.to_s][:expires_at].iso8601 }
        end
      end

      def add_member!(workspace_id:, user_id:, role: "viewer")
        ws = find(workspace_id)
        raise Atlas::Types::NotFoundError, "workspace not found" unless ws
        raise Atlas::Types::ValidationError, "invalid role" unless %w[owner editor viewer].include?(role.to_s)

        @mutex.synchronize do
          members = ws[:members].reject { |m| m.user_id == user_id.to_s }
          members << Member.new(user_id: user_id.to_s, role: role.to_s)
          # keep single owner
          if role.to_s == "owner"
            members = members.map { |m| m.user_id == user_id.to_s ? m : Member.new(user_id: m.user_id, role: m.role == "owner" ? "editor" : m.role) }
          end
          ws[:members] = members
          persist!(ws)
          ws
        end
      end

      def role_for(workspace_id:, user_id:)
        ws = find(workspace_id)
        return nil unless ws

        ws[:members].find { |m| m.user_id == user_id.to_s }&.role
      end

      # Memory ACL: viewer → read-only scopes; editor/owner → full project+agent+global
      def memory_scopes_for(workspace_id:, user_id:)
        role = role_for(workspace_id: workspace_id, user_id: user_id)
        return [] unless role

        ws = find(workspace_id)
        project = "project:#{ws[:project_slug]}"
        case role
        when "viewer"
          [[project, 1.0]]
        when "editor", "owner"
          [
            ["agent:#{ws[:team_id]}", 0.20],
            [project, 0.55],
            ["global:org", 0.25]
          ]
        else
          []
        end
      end

      def can_write?(workspace_id:, user_id:)
        %w[owner editor].include?(role_for(workspace_id: workspace_id, user_id: user_id).to_s)
      end

      private

      def migrate!
        return unless @db

        @db.create_table?(:shared_workspaces) do
          String :id, primary_key: true, size: 36
          String :project_slug, null: false
          String :team_id, null: false
          String :session_id, null: false
          String :payload, null: false, text: true
          DateTime :updated_at, null: false
        end
      end

      def persist!(ws)
        return unless @db

        payload = JSON.generate(
          "members" => ws[:members].map { |m| { "user_id" => m.user_id, "role" => m.role } },
          "handoff_at" => ws[:handoff_at],
          "handoff_from" => ws[:handoff_from],
          "created_at" => ws[:created_at]
        )
        row = {
          id: ws[:id],
          project_slug: ws[:project_slug],
          team_id: ws[:team_id],
          session_id: ws[:session_id],
          payload: payload,
          updated_at: Time.now.utc
        }
        if @db[:shared_workspaces][id: ws[:id]]
          @db[:shared_workspaces].where(id: ws[:id]).update(row)
        else
          @db[:shared_workspaces].insert(row)
        end
      end

      def load_row(id)
        return nil unless @db

        row = @db[:shared_workspaces][id: id.to_s]
        return nil unless row

        payload = JSON.parse(row[:payload].to_s)
        ws = {
          id: row[:id],
          project_slug: row[:project_slug],
          team_id: row[:team_id],
          session_id: row[:session_id],
          members: Array(payload["members"]).map { |m| Member.new(user_id: m["user_id"], role: m["role"]) },
          created_at: payload["created_at"],
          handoff_at: payload["handoff_at"],
          handoff_from: payload["handoff_from"]
        }
        @workspaces[ws[:id]] = ws
        ws
      rescue StandardError
        nil
      end
    end
  end
end
