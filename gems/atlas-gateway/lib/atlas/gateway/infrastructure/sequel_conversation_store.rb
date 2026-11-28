# frozen_string_literal: true

require "json"
require "securerandom"
require "sequel"

module Atlas
  module Gateway
    class SequelConversationStore
      include Atlas::Ports::ConversationStore

      THREADS = :chat_threads
      MESSAGES = :chat_messages
      ARTIFACTS = :chat_artifacts

      def initialize(db)
        @db = db
        migrate!
      end

      def find_or_create_thread!(surface:, user_id:, channel_id:, session_id: nil, team: nil, role: nil, model: nil, title: nil, category: nil)
        existing = @db[THREADS]
          .where(surface: surface.to_s, external_user_id: user_id.to_s, channel_id: channel_id.to_s, status: "active")
          .order(Sequel.desc(:updated_at))
          .first
        return hydrate_thread(existing) if existing

        now = Time.now.utc
        row = {
          id: SecureRandom.uuid,
          session_id: session_id || SecureRandom.uuid,
          surface: surface.to_s,
          external_user_id: user_id.to_s,
          channel_id: channel_id.to_s,
          team: team,
          role: role,
          model: model,
          title: title || "New chat",
          category: normalize_category(category),
          status: "active",
          summary_text: nil,
          created_at: now,
          updated_at: now
        }
        @db[THREADS].insert(row)
        hydrate_thread(row)
      end

      def get_thread(thread_id)
        row = @db[THREADS][id: thread_id.to_s]
        row && hydrate_thread(row)
      end

      def list_threads(surface: nil, channel_id: nil, user_id: nil, team: nil, role: nil, category: nil, status: "active", limit: 100)
        ds = @db[THREADS]
        ds = ds.where(status: status) if status && status.to_s != "" && status.to_s != "all"
        ds = ds.where(surface: surface.to_s) if surface
        ds = ds.where(channel_id: channel_id.to_s) if channel_id
        ds = ds.where(external_user_id: user_id.to_s) if user_id
        ds = ds.where(team: team.to_s) if team
        ds = ds.where(role: role.to_s) if role
        if category && category.to_s != ""
          ds = if category.to_s == "__uncategorized__"
                 ds.where(Sequel.|({ category: nil }, { category: "" }))
               else
                 ds.where(category: category.to_s)
               end
        end
        ds.order(Sequel.desc(:updated_at)).limit(limit).map { |r| hydrate_thread(r) }
      end

      def load_conversation(thread_id)
        thread = get_thread(thread_id)
        raise Atlas::Types::NotFoundError, "thread #{thread_id}" unless thread

        require "atlas/runtime"
        messages = list_messages(thread_id).map do |m|
          msg = { role: m[:role].to_sym, content: m[:content].to_s }
          msg[:tool_call_id] = m[:channel_message_id] if m[:role].to_s == "tool" && m[:channel_message_id]
          msg
        end
        if thread[:summary_text].to_s != ""
          messages.unshift({ role: :system, content: "[thread summary]\n#{thread[:summary_text]}" })
        end
        Atlas::Runtime::Conversation.new(session_id: thread[:session_id], messages: messages)
      end

      def append_message!(thread_id:, role:, content:, turn_id: nil, channel_message_id: nil)
        now = Time.now.utc
        first_user = role.to_s == "user" && @db[MESSAGES].where(thread_id: thread_id.to_s).empty?
        row = {
          id: SecureRandom.uuid,
          thread_id: thread_id.to_s,
          role: role.to_s,
          content: content.to_s,
          turn_id: turn_id,
          channel_message_id: channel_message_id,
          created_at: now
        }
        @db[MESSAGES].insert(row)
        updates = { updated_at: now }
        if first_user
          title = auto_title_from(content)
          thread = get_thread(thread_id)
          updates[:title] = title if title && placeholder_title?(thread&.dig(:title))
        end
        @db[THREADS].where(id: thread_id.to_s).update(updates)
        hydrate_message(row)
      end

      def list_messages(thread_id)
        @db[MESSAGES].where(thread_id: thread_id.to_s).order(:created_at, :id).map { |r| hydrate_message(r) }
      end

      def attach_artifact!(thread_id:, kind:, payload: {}, anchor_message_id: nil)
        now = Time.now.utc
        row = {
          id: SecureRandom.uuid,
          thread_id: thread_id.to_s,
          kind: kind.to_s,
          anchor_message_id: anchor_message_id,
          payload: encode_json(payload),
          created_at: now
        }
        @db[ARTIFACTS].insert(row)
        if kind.to_s == "compress_summary" && payload[:summary]
          @db[THREADS].where(id: thread_id.to_s).update(summary_text: payload[:summary].to_s, updated_at: now)
        end
        hydrate_artifact(row)
      end

      def list_artifacts(thread_id)
        @db[ARTIFACTS].where(thread_id: thread_id.to_s).order(:created_at).map { |r| hydrate_artifact(r) }
      end

      def archive_thread!(thread_id)
        @db[THREADS].where(id: thread_id.to_s).update(status: "archived", updated_at: Time.now.utc)
      end

      def delete_thread!(thread_id)
        tid = thread_id.to_s
        thread = @db[THREADS][id: tid]
        return nil unless thread

        @db.transaction do
          @db[MESSAGES].where(thread_id: tid).delete
          @db[ARTIFACTS].where(thread_id: tid).delete
          @db[THREADS].where(id: tid).delete
        end
        hydrate_thread(thread)
      end

      def update_thread!(thread_id, **attrs)
        allowed = attrs.slice(:title, :team, :role, :model, :summary_text, :session_id, :status, :category, :channel_id)
        allowed[:category] = normalize_category(allowed[:category]) if allowed.key?(:category)
        allowed[:updated_at] = Time.now.utc
        @db[THREADS].where(id: thread_id.to_s).update(allowed)
        get_thread(thread_id)
      end

      def trim_messages_before!(thread_id:, keep_from_message_id: nil, keep_last: 0)
        messages = list_messages(thread_id)
        return if messages.empty?

        if keep_from_message_id
          idx = messages.index { |m| m[:id] == keep_from_message_id }
          drop = idx ? messages[0...idx] : []
        elsif keep_last.positive?
          drop = messages[0...-keep_last]
        else
          drop = messages
        end
        ids = drop.map { |m| m[:id] }
        @db[MESSAGES].where(id: ids).delete if ids.any?
      end

      private

      def auto_title_from(content)
        text = content.to_s.strip.gsub(/\s+/, " ")
        return nil if text.empty?

        text.length > 60 ? "#{text[0, 57]}…" : text
      end

      def placeholder_title?(title)
        t = title.to_s.strip
        t.empty? || t.match?(/\AChat(\s|$)/i) || t.casecmp("new chat").zero?
      end

      def normalize_category(value)
        text = value.to_s.strip
        text.empty? ? nil : text[0, 64]
      end

      def migrate!
        json_type = @db.database_type == :postgres ? :jsonb : :json
        @db.create_table?(THREADS) do
          String :id, primary_key: true, size: 36
          String :session_id, null: false, size: 36
          String :surface, null: false, size: 32
          String :external_user_id, null: false
          String :channel_id, null: false
          String :team, text: true
          String :role, text: true
          String :model, text: true
          String :title, text: true
          String :category, text: true
          String :status, null: false, default: "active"
          String :summary_text, text: true
          DateTime :created_at, null: false
          DateTime :updated_at, null: false
          index :session_id
          index %i[surface channel_id]
          index %i[surface external_user_id]
          index :category
        end
        ensure_thread_category_column!
        @db.create_table?(MESSAGES) do
          String :id, primary_key: true, size: 36
          String :thread_id, null: false, size: 36
          String :role, null: false, size: 32
          String :content, null: false, text: true
          String :turn_id, text: true
          String :channel_message_id, text: true
          DateTime :created_at, null: false
          index :thread_id
        end
        @db.create_table?(ARTIFACTS) do
          String :id, primary_key: true, size: 36
          String :thread_id, null: false, size: 36
          String :kind, null: false, size: 64
          String :anchor_message_id, text: true
          column :payload, json_type, null: false, default: "{}"
          DateTime :created_at, null: false
          index :thread_id
        end
      end

      def ensure_thread_category_column!
        return if @db[THREADS].columns.include?(:category)

        @db.add_column THREADS, :category, String, text: true
        @db.add_index THREADS, :category unless @db.indexes(THREADS).any? { |_, meta| meta[:columns] == [:category] }
      rescue StandardError
        nil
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
        when String then JSON.parse(value, symbolize_names: true)
        when Hash then value.transform_keys(&:to_sym)
        else {}
        end
      rescue StandardError
        {}
      end

      def hydrate_thread(row)
        {
          id: row[:id],
          session_id: row[:session_id],
          surface: row[:surface],
          external_user_id: row[:external_user_id],
          channel_id: row[:channel_id],
          team: row[:team],
          role: row[:role],
          model: row[:model],
          title: row[:title],
          category: row[:category],
          status: row[:status],
          summary_text: row[:summary_text],
          created_at: row[:created_at],
          updated_at: row[:updated_at]
        }
      end

      def hydrate_message(row)
        {
          id: row[:id],
          thread_id: row[:thread_id],
          role: row[:role],
          content: row[:content],
          turn_id: row[:turn_id],
          channel_message_id: row[:channel_message_id],
          created_at: row[:created_at]
        }
      end

      def hydrate_artifact(row)
        {
          id: row[:id],
          thread_id: row[:thread_id],
          kind: row[:kind],
          anchor_message_id: row[:anchor_message_id],
          payload: decode_json(row[:payload]),
          created_at: row[:created_at]
        }
      end
    end
  end
end
