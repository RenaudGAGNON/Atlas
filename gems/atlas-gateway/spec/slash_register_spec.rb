# frozen_string_literal: true

require "spec_helper"
require "json"
require "net/http"

RSpec.describe Atlas::Gateway::SlashCommandRegistrar do
  def stub_http(code:, body:, capture:)
    success = code.to_i.between?(200, 299)
    response = Object.new
    response.define_singleton_method(:code) { code }
    response.define_singleton_method(:body) { body }
    response.define_singleton_method(:is_a?) { |klass| klass == Net::HTTPSuccess && success }

    Class.new do
      define_singleton_method(:start) do |_host, _port, **_opts, &block|
        conn = Object.new
        conn.define_singleton_method(:request) do |req|
          capture << {
            method: req.method,
            authorization: req["Authorization"],
            content_type: req["Content-Type"],
            body: req.body,
            path: req.path
          }
          response
        end
        block.call(conn)
      end
    end
  end

  it "PUTs slash commands with a Bot token when credentials are present" do
    captured = []
    http = stub_http(
      code: "200",
      body: [{ "name" => "new" }, { "name" => "stop" }].to_json,
      capture: captured
    )
    result = described_class.new(application_id: "app-123", token: "bot-secret", http: http).call

    expect(result).to be_success
    expect(result.value![:skipped]).to be(false)
    expect(result.value![:names]).to include("new", "stop")
    expect(captured.first[:method]).to eq("PUT")
    expect(captured.first[:authorization]).to eq("Bot bot-secret")
    expect(captured.first[:path]).to include("/applications/app-123/commands")
    body = JSON.parse(captured.first[:body])
    expect(body.map { |cmd| cmd["name"] }).to include("new", "model", "stop", "usage", "compress")
  end

  it "skips without calling Discord when credentials are absent" do
    http = Class.new do
      def self.start(*)
        raise "HTTP must not be called without credentials"
      end
    end
    result = described_class.new(application_id: "", token: "", http: http).call

    expect(result).to be_success
    expect(result.value![:skipped]).to be(true)
    expect(result.value![:reason]).to eq(:missing_credentials)
  end

  it "returns failure on Discord API errors without raising" do
    captured = []
    http = stub_http(code: "401", body: '{"message":"unauthorized"}', capture: captured)
    result = described_class.new(application_id: "app-123", token: "bad", http: http).call

    expect(result).to be_failure
    expect(result.failure.message).to include("401")
  end
end

RSpec.describe Atlas::Gateway::StartGateway do
  it "does not fail when slash registration is skipped (no token)" do
    registrar = Atlas::Gateway::SlashCommandRegistrar.new(application_id: nil, token: nil)
    gateway = described_class.new(
      adapter: instance_double(Atlas::Gateway::DiscordAdapter),
      handle_message: instance_double(Atlas::Gateway::HandleMessage),
      handle_slash_command: instance_double(Atlas::Gateway::HandleSlashCommand),
      slash_registrar: registrar
    )

    expect { gateway.send(:register_slash_commands) }.not_to raise_error
  end

  it "warns and continues when slash registration fails" do
    registrar = instance_double(
      Atlas::Gateway::SlashCommandRegistrar,
      call: Atlas::Types::ResultMixin.failure(Atlas::Gateway::Error.new("Discord API error 500"))
    )
    gateway = described_class.new(
      adapter: instance_double(Atlas::Gateway::DiscordAdapter),
      handle_message: instance_double(Atlas::Gateway::HandleMessage),
      handle_slash_command: instance_double(Atlas::Gateway::HandleSlashCommand),
      slash_registrar: registrar
    )

    expect { gateway.send(:register_slash_commands) }.to output(/slash command registration failed/).to_stderr
  end
end
