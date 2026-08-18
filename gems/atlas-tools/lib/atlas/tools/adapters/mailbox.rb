# frozen_string_literal: true

require "time"

module Atlas
  module Tools
    module Adapters
      class MailboxPort
        def connect
          raise NotImplementedError, "#{self.class}#connect"
        end

        def fetch_unread
          raise NotImplementedError, "#{self.class}#fetch_unread"
        end
      end

      # Fixture mailbox: Maildir (new/cur) or a flat directory of .eml files.
      class FileMailboxAdapter < MailboxPort
        def initialize(root:)
          @root = root.to_s
        end

        def connect
          raise Atlas::Types::NotFoundError, "mailbox not found: #{@root}" unless File.directory?(@root)

          { connected: true, mode: "file", path: @root }
        end

        def fetch_unread
          connect
          eml_paths.map { |path| parse_eml(path) }
        end

        private

        def eml_paths
          candidates = [File.join(@root, "new"), File.join(@root, "cur"), @root]
          candidates.select { |dir| File.directory?(dir) }.flat_map do |dir|
            Dir.children(dir).sort.filter_map do |name|
              path = File.join(dir, name)
              path if File.file?(path) && name.end_with?(".eml")
            end
          end.uniq
        end

        def parse_eml(path)
          raw = File.read(path)
          header_blob, body = raw.split(/\r?\n\r?\n/, 2)
          headers = parse_headers(header_blob.to_s)
          {
            "id" => File.basename(path, ".eml"),
            "from" => headers["from"].to_s,
            "to" => headers["to"].to_s,
            "subject" => headers["subject"].to_s,
            "date" => headers["date"].to_s,
            "body" => body.to_s.strip,
            "path" => path
          }
        end

        def parse_headers(blob)
          current = nil
          blob.each_line.with_object({}) do |line, acc|
            if line.match?(/^\s/) && current
              acc[current] = "#{acc[current]} #{line.strip}"
            elsif (match = line.match(/^([\w-]+):\s*(.*)$/))
              current = match[1].downcase
              acc[current] = match[2].strip
            end
          end
        end
      end

      # Live Gmail API adapter — interface stub only. OAuth dance is out of scope (EPIC-16).
      # Expected env when a real implementation is added: GMAIL_CLIENT_ID, GMAIL_CLIENT_SECRET, GMAIL_REFRESH_TOKEN.
      class LiveGmailAdapter < MailboxPort
        def connect
          {
            connected: false,
            mode: "live_stub",
            implemented: false,
            message: "Live Gmail API is a stub. Use mailbox_path / ATLAS_MAILBOX_PATH. OAuth is out of scope."
          }
        end

        def fetch_unread
          connect.merge("messages" => [])
        end
      end

      module MailboxFactory
        module_function

        def build(ctx)
          root = mailbox_root(ctx)
          return LiveGmailAdapter.new if live_requested?(ctx) && root.nil?

          FileMailboxAdapter.new(root: root || default_root)
        end

        def mailbox_root(ctx)
          from_inputs = ctx.workflow_run.inputs["mailbox_path"] || ctx.workflow_run.inputs[:mailbox_path]
          from_inputs || ENV["ATLAS_MAILBOX_PATH"]
        end

        def live_requested?(_ctx)
          ENV["GMAIL_CLIENT_ID"].to_s.strip != "" && ENV["GMAIL_REFRESH_TOKEN"].to_s.strip != ""
        end

        def default_root
          File.join(ENV.fetch("ATLAS_ROOT", Dir.pwd), "examples/fixtures/mailbox")
        end
      end
    end
  end
end
