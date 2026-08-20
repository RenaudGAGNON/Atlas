# frozen_string_literal: true

require "spec_helper"
require "atlas/mcp"
require "tmpdir"
require "yaml"
require_relative "support/mock_mcp_http_server"

RSpec.describe Atlas::Mcp::Host do
  let(:server_script) { File.expand_path("support/mock_mcp_server.rb", __dir__) }
  let(:config_path) { File.join(Dir.mktmpdir("atlas-mcp"), "mcp.yml") }

  before do
    File.write(config_path, {
      "inject_prompts" => true,
      "servers" => [
        {
          "name" => "mock",
          "command" => RbConfig.ruby,
          "args" => [server_script]
        }
      ]
    }.to_yaml)
  end

  it "discovers tools over stdio JSON-RPC and registers them with mcp:external" do
    host = described_class.new(config_path: config_path)
    listing = host.list
    expect(listing.first[:name]).to eq("mock")
    expect(listing.first[:tools]).to include("echo_mcp")

    registry = Atlas::Tools::Registry.new(granted_capabilities: ["mcp:external"])
    host.register_into(registry)
    expect(registry.list).to include("echo_mcp")

    definition = registry.instance_variable_get(:@tools).fetch("echo_mcp")
    expect(definition.capabilities).to include("mcp:external")

    response = registry.dispatch("echo_mcp", arguments: { message: "hi" })
    expect(response.text_content).to eq("mcp:hi")
    expect(response.code).to eq(:SUCCESS)
  ensure
    host&.close
  end

  it "lists and reads MCP resources via mcp.resource" do
    host = described_class.new(config_path: config_path)
    listing = host.list
    expect(listing.first[:resources]).to include("mock://notes/welcome")

    registry = Atlas::Tools::Registry.new(granted_capabilities: ["mcp:external"])
    host.register_into(registry)

    listed = registry.dispatch("mcp.resource", arguments: { action: "list" })
    expect(listed.text_content).to include("mock://notes/welcome")

    read = registry.dispatch("mcp.resource", arguments: { action: "read", uri: "mock://notes/welcome" })
    expect(read.text_content).to include("hello resource")
    expect(read.code).to eq(:SUCCESS)
  ensure
    host&.close
  end

  it "lists MCP prompts, gets them, and injects them into the prompt bundle" do
    host = described_class.new(config_path: config_path)
    listing = host.list
    expect(listing.first[:prompts]).to include("triage_mail")

    registry = Atlas::Tools::Registry.new(granted_capabilities: ["mcp:external"])
    host.register_into(registry)

    listed = registry.dispatch("mcp.prompt", arguments: { action: "list" })
    expect(listed.text_content).to include("triage_mail")

    fetched = registry.dispatch("mcp.prompt", arguments: { action: "get", name: "triage_mail" })
    expect(fetched.text_content).to include("newsletter")

    expect(host.prompt_bundle).to include("You classify inbound mail")
    expect(host.prompt_bundle).to include("triage_mail")
  ensure
    host&.close
  end

  it "returns an empty list when config has no servers" do
    empty = File.join(File.dirname(config_path), "empty.yml")
    File.write(empty, { "servers" => [] }.to_yaml)
    host = described_class.new(config_path: empty)
    expect(host.list).to eq([])
    expect(host.prompt_bundle).to eq("")
  ensure
    host&.close
  end

  it "sends a bearer token when auth.token_env is set" do
    ENV["MOCK_MCP_BEARER"] = "secret-token"
    ENV["MCP_TOKEN"] = "secret-token"
    File.write(config_path, {
      "auth" => { "type" => "bearer", "token_env" => "MCP_TOKEN" },
      "servers" => [
        { "name" => "mock", "command" => RbConfig.ruby, "args" => [server_script] }
      ]
    }.to_yaml)

    host = described_class.new(config_path: config_path)
    listing = host.list
    expect(listing.first[:error]).to be_nil
    expect(listing.first[:tools]).to include("echo_mcp")

    registry = Atlas::Tools::Registry.new(granted_capabilities: ["mcp:external"])
    host.register_into(registry)
    response = registry.dispatch("echo_mcp", arguments: { message: "hi" })
    expect(response.text_content).to eq("mcp:hi")
  ensure
    host&.close
    ENV.delete("MOCK_MCP_BEARER")
    ENV.delete("MCP_TOKEN")
  end

  it "discovers tools over HTTP JSON-RPC with a bearer token" do
    ENV["MCP_HTTP_TOKEN"] = "http-secret"
    server = Atlas::Mcp::SpecSupport::MockHttpServer.new(bearer: "http-secret")
    File.write(config_path, {
      "servers" => [
        {
          "name" => "mock-http",
          "transport" => "http",
          "url" => server.url,
          "auth" => { "type" => "bearer", "token_env" => "MCP_HTTP_TOKEN" }
        }
      ]
    }.to_yaml)

    host = described_class.new(config_path: config_path)
    listing = host.list
    expect(listing.first[:error]).to be_nil
    expect(listing.first[:tools]).to include("echo_http")
    expect(server.requests.map { |req| req[:authorization] }).to include("Bearer http-secret")

    registry = Atlas::Tools::Registry.new(granted_capabilities: ["mcp:external"])
    host.register_into(registry)
    response = registry.dispatch("echo_http", arguments: { message: "hi" })
    expect(response.text_content).to eq("http:hi")
    expect(response.code).to eq(:SUCCESS)
  ensure
    host&.close
    server&.shutdown
    ENV.delete("MCP_HTTP_TOKEN")
  end

  it "rejects MCP servers that require an OAuth interactive dance" do
    File.write(config_path, {
      "servers" => [
        {
          "name" => "remote",
          "url" => "https://mcp.example.com",
          "auth" => { "type" => "oauth", "authorization_url" => "https://idp.example.com/authorize" }
        }
      ]
    }.to_yaml)

    host = described_class.new(config_path: config_path)
    listing = host.list
    expect(listing.first[:error_code]).to eq(:MCP_OAUTH_UNSUPPORTED)
    expect(listing.first[:error]).to include("OAuth")
    expect(listing.first[:tools]).to eq([])
  ensure
    host&.close
  end
end

RSpec.describe Atlas::Mcp::AuthPolicy do
  it "builds Authorization headers from token_env" do
    ENV["MCP_TOKEN"] = "abc"
    headers = described_class.request_headers(type: "bearer", token_env: "MCP_TOKEN")
    expect(headers).to eq("Authorization" => "Bearer abc")
  ensure
    ENV.delete("MCP_TOKEN")
  end
end

RSpec.describe Atlas::Mcp::HttpClient do
  it "sends the Authorization header on JSON-RPC calls" do
    captured = []
    http = Class.new do
      define_method(:start) do |_host, _port, **_opts, &block|
        conn = Object.new
        conn.define_singleton_method(:request) do |req|
          captured << req["Authorization"]
          response = Object.new
          response.define_singleton_method(:is_a?) { |klass| klass == Net::HTTPSuccess }
          response.define_singleton_method(:code) { "200" }
          response.define_singleton_method(:body) do
            { "jsonrpc" => "2.0", "id" => 1, "result" => { "tools" => [] } }.to_json
          end
          response
        end
        block.call(conn)
      end
    end.new

    client = described_class.new(
      url: "http://127.0.0.1:9/mcp",
      headers: { "Authorization" => "Bearer secret" },
      http: http
    )
    expect(client.list_tools).to eq([])
    expect(captured).to include("Bearer secret")
  end
end
