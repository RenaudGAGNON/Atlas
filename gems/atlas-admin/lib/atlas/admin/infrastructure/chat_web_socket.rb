# frozen_string_literal: true

require "json"
require "digest/sha1"
require "base64"

module Atlas
  module Admin
    # Minimal RFC6455 WebSocket for operator chat (no extra gem).
    class ChatWebSocket
      GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

      def initialize(chat_bridge:, channel_id:, auth_token: nil, expected_token: nil)
        @chat = chat_bridge
        @channel_id = channel_id
        @auth_token = auth_token
        @expected_token = expected_token
      end

      def call(env)
        return [401, { "content-type" => "text/plain" }, ["unauthorized"]] unless authorized?
        return [400, { "content-type" => "text/plain" }, ["expected websocket"]] unless websocket?(env)
        return [400, { "content-type" => "text/plain" }, ["hijack unsupported"]] unless env["rack.hijack?"]

        key = env["HTTP_SEC_WEBSOCKET_KEY"].to_s
        accept = Base64.strict_encode64(Digest::SHA1.digest(key + GUID))
        io = env["rack.hijack"].call
        io.write(
          "HTTP/1.1 101 Switching Protocols\r\n" \
          "Upgrade: websocket\r\n" \
          "Connection: Upgrade\r\n" \
          "Sec-WebSocket-Accept: #{accept}\r\n\r\n"
        )
        io.flush

        @chat.messages(channel_id: @channel_id).each { |msg| write_text(io, JSON.generate(msg)) }
        @chat.adapter.on_message(@channel_id) { |msg| write_text(io, JSON.generate(msg)) rescue nil }

        loop do
          frame = read_frame(io)
          break unless frame

          handle_client_payload(frame)
        end
        [-1, {}, []]
      rescue EOFError, Errno::EPIPE, Errno::ECONNRESET, IOError
        [-1, {}, []]
      ensure
        begin
          io&.close
        rescue StandardError
          nil
        end
      end

      private

      def authorized?
        return true if @expected_token.nil? || @expected_token.empty?

        @auth_token.to_s == @expected_token.to_s
      end

      def websocket?(env)
        env["HTTP_UPGRADE"].to_s.downcase == "websocket" &&
          env["HTTP_CONNECTION"].to_s.downcase.include?("upgrade") &&
          !env["HTTP_SEC_WEBSOCKET_KEY"].to_s.empty?
      end

      def handle_client_payload(text)
        data = JSON.parse(text)
        content = data["content"] || data[:content]
        return if content.to_s.strip.empty?

        @chat.post_message(content: content, channel_id: @channel_id)
      rescue JSON::ParserError
        @chat.post_message(content: text, channel_id: @channel_id) unless text.to_s.strip.empty?
      end

      def write_text(io, payload)
        bytes = payload.to_s.b
        header = if bytes.bytesize < 126
                   [0x81, bytes.bytesize].pack("C2")
                 elsif bytes.bytesize < 65_536
                   [0x81, 126, bytes.bytesize].pack("C2n")
                 else
                   [0x81, 127, bytes.bytesize].pack("C2Q>")
                 end
        io.write(header + bytes)
        io.flush
      end

      def read_frame(io)
        header = io.read(2)
        raise EOFError unless header && header.bytesize == 2

        b1, b2 = header.unpack("C2")
        opcode = b1 & 0x0f
        masked = (b2 & 0x80) != 0
        len = b2 & 0x7f
        len = io.read(2).unpack1("n") if len == 126
        len = io.read(8).unpack1("Q>") if len == 127
        mask = masked ? io.read(4).bytes : nil
        payload = io.read(len).to_s
        if mask
          bytes = payload.bytes
          payload = bytes.each_with_index.map { |b, i| b ^ mask[i % 4] }.pack("C*")
        end
        return nil if opcode == 0x8 # close
        return read_frame(io) if opcode == 0x9 # ping → skip (simple)

        payload.force_encoding("UTF-8")
        payload
      end
    end
  end
end
