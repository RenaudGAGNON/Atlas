# frozen_string_literal: true

require "spec_helper"
require "json"
require "net/http"
require "tempfile"

RSpec.describe Atlas::Gateway::LivePreflight do
  def stub_http(responses)
    Class.new do
      define_singleton_method(:start) do |_host, _port, **_opts, &block|
        conn = Object.new
        conn.define_singleton_method(:request) do |req|
          entry = responses[req.path] || { code: "404", body: "{}" }
          response = Object.new
          code = entry[:code]
          success = code.to_i.between?(200, 299)
          response.define_singleton_method(:code) { code }
          response.define_singleton_method(:body) { entry[:body] }
          response.define_singleton_method(:is_a?) { |klass| klass == Net::HTTPSuccess && success }
          response
        end
        block.call(conn)
      end
    end
  end

  it "GETs /users/@me with a Bot token and skips slash list without APPLICATION_ID" do
    http = stub_http(
      "/api/v10/users/@me" => { code: "200", body: { "id" => "99", "username" => "atlas-bot" }.to_json }
    )
    result = described_class.new(token: "bot-secret", application_id: "", http: http).call

    expect(result).to be_success
    expect(result.value![:bot_id]).to eq("99")
    expect(result.value![:username]).to eq("atlas-bot")
    expect(result.value![:commands_skipped]).to be(true)
    expect(described_class.report(result.value!)).to include("atlas-bot", "99")
    expect(described_class.report(result.value!)).not_to include("bot-secret")
  end

  it "lists slash commands when APPLICATION_ID is present" do
    http = stub_http(
      "/api/v10/users/@me" => { code: "200", body: { "id" => "1", "username" => "bot" }.to_json },
      "/api/v10/applications/app-1/commands" => {
        code: "200",
        body: [{ "name" => "new" }, { "name" => "stop" }].to_json
      }
    )
    result = described_class.new(token: "bot-secret", application_id: "app-1", http: http).call

    expect(result).to be_success
    expect(result.value![:commands]).to include("new", "stop")
    expect(result.value![:commands_skipped]).to be(false)
  end

  it "fails without a token and does not call Discord" do
    http = Class.new do
      def self.start(*)
        raise "HTTP must not be called without a token"
      end
    end
    result = described_class.new(token: "", application_id: "app", http: http).call

    expect(result).to be_failure
    expect(result.failure.message).to include("DISCORD_BOT_TOKEN")
  end

  it "fails when Discord rejects the token" do
    http = stub_http("/api/v10/users/@me" => { code: "401", body: '{"message":"unauthorized"}' })
    result = described_class.new(token: "bad", application_id: "", http: http).call

    expect(result).to be_failure
    expect(result.failure.message).to include("401")
  end

  it "loads .env without overriding existing ENV or printing values" do
    original = ENV["ATLAS_PREFLIGHT_TEST_KEY"]
    ENV.delete("ATLAS_PREFLIGHT_TEST_KEY")
    file = Tempfile.new("atlas-env")
    file.write("ATLAS_PREFLIGHT_TEST_KEY=from-file\n")
    file.flush

    described_class.load_env_file(file.path)
    expect(ENV["ATLAS_PREFLIGHT_TEST_KEY"]).to eq("from-file")

    ENV["ATLAS_PREFLIGHT_TEST_KEY"] = "already-set"
    file.rewind
    file.truncate(0)
    file.write("ATLAS_PREFLIGHT_TEST_KEY=should-not-win\n")
    file.flush
    described_class.load_env_file(file.path)
    expect(ENV["ATLAS_PREFLIGHT_TEST_KEY"]).to eq("already-set")
  ensure
    file&.close!
    if original.nil?
      ENV.delete("ATLAS_PREFLIGHT_TEST_KEY")
    else
      ENV["ATLAS_PREFLIGHT_TEST_KEY"] = original
    end
  end
end
