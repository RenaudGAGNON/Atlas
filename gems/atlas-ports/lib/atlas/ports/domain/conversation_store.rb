# frozen_string_literal: true

module Atlas
  module Ports
    module ConversationStore
      def find_or_create_thread!(surface:, user_id:, channel_id:, session_id: nil, team: nil, role: nil, model: nil, title: nil, category: nil)
        raise NotImplementedError, "#{self.class}#find_or_create_thread!"
      end

      def get_thread(thread_id)
        raise NotImplementedError, "#{self.class}#get_thread"
      end

      def list_threads(surface: nil, channel_id: nil, user_id: nil, team: nil, role: nil, category: nil, status: "active", limit: 100)
        raise NotImplementedError, "#{self.class}#list_threads"
      end

      def load_conversation(thread_id)
        raise NotImplementedError, "#{self.class}#load_conversation"
      end

      def append_message!(thread_id:, role:, content:, turn_id: nil, channel_message_id: nil)
        raise NotImplementedError, "#{self.class}#append_message!"
      end

      def list_messages(thread_id)
        raise NotImplementedError, "#{self.class}#list_messages"
      end

      def attach_artifact!(thread_id:, kind:, payload: {}, anchor_message_id: nil)
        raise NotImplementedError, "#{self.class}#attach_artifact!"
      end

      def list_artifacts(thread_id)
        raise NotImplementedError, "#{self.class}#list_artifacts"
      end

      def archive_thread!(thread_id)
        raise NotImplementedError, "#{self.class}#archive_thread!"
      end

      def delete_thread!(thread_id)
        raise NotImplementedError, "#{self.class}#delete_thread!"
      end

      def update_thread!(thread_id, **attrs)
        raise NotImplementedError, "#{self.class}#update_thread!"
      end

      def trim_messages_before!(thread_id:, keep_from_message_id: nil, keep_last: 0)
        raise NotImplementedError, "#{self.class}#trim_messages_before!"
      end
    end
  end
end
