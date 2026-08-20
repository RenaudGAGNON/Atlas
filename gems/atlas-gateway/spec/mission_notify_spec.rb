# frozen_string_literal: true

require "spec_helper"

class RecordingBridge
  attr_reader :sent

  def initialize
    @sent = []
  end

  def start; end

  def stop; end

  def send(message)
    @sent << message
  end
end

RSpec.describe Atlas::Gateway::HandleMissionNotify do
  def discord_config
    Atlas::Gateway::ConfigLoader::DiscordConfig.new(
      token_env: "DISCORD_BOT_TOKEN",
      allowed_users: [],
      pairing_enabled: true,
      pairing_code: "TEST",
      worker_script: "gems/atlas-gateway/bin/discord_worker.rb"
    )
  end

  it "posts mission status through the Discord adapter" do
    adapter = instance_double(Atlas::Gateway::DiscordAdapter, send_message: "msg-1")
    result = described_class.new(adapter: adapter).call(
      channel_id: "chan-9",
      mission_id: "mission-1",
      status: "completed",
      summary: "workflow code_issue completed"
    )

    expect(result).to be_success
    expect(adapter).to have_received(:send_message).with(
      channel_id: "chan-9",
      content: "Mission mission-1: completed\nworkflow code_issue completed"
    )
  end

  it "emits protocol send_message when a mission completes" do
    bridge = RecordingBridge.new
    adapter = Atlas::Gateway::DiscordAdapter.new(config: discord_config, bridge: bridge)
    result = described_class.new(adapter: adapter).call(
      channel_id: "chan-9",
      mission_id: "mission-1",
      status: "completed",
      summary: "workflow code_issue completed"
    )

    expect(result).to be_success
    outbound = bridge.sent.last
    expect(outbound).to be_a(Atlas::Gateway::ProtocolMessage)
    expect(outbound.type).to eq("send_message")
    expect(outbound.payload[:channel_id]).to eq("chan-9")
    expect(outbound.payload[:content]).to include("Mission mission-1: completed")
    expect(outbound.payload[:content]).to include("workflow code_issue completed")
  end
end

RSpec.describe Atlas::Gateway::StartGateway do
  def discord_config
    Atlas::Gateway::ConfigLoader::DiscordConfig.new(
      token_env: "DISCORD_BOT_TOKEN",
      allowed_users: [],
      pairing_enabled: true,
      pairing_code: "TEST",
      worker_script: "gems/atlas-gateway/bin/discord_worker.rb"
    )
  end

  it "dispatches mission_notify events to HandleMissionNotify" do
    adapter = instance_double(Atlas::Gateway::DiscordAdapter, send_message: "msg-1")
    handler = Atlas::Gateway::HandleMissionNotify.new(adapter: adapter)
    gateway = described_class.new(
      adapter: instance_double(Atlas::Gateway::DiscordAdapter),
      handle_message: instance_double(Atlas::Gateway::HandleMessage),
      handle_slash_command: instance_double(Atlas::Gateway::HandleSlashCommand),
      handle_mission_notify: handler
    )

    event = Atlas::Gateway::ProtocolMessage.new(
      type: "mission_notify",
      payload: {
        channel_id: "chan-9",
        mission_id: "mission-1",
        status: "completed",
        summary: "done"
      }
    )

    gateway.send(:dispatch, event)

    expect(adapter).to have_received(:send_message).with(
      channel_id: "chan-9",
      content: "Mission mission-1: completed\ndone"
    )
  end

  it "posts protocol send_message when the mission status bus receives a completion" do
    ENV["DISCORD_NOTIFY_CHANNEL"] = "chan-9"
    bridge = RecordingBridge.new
    adapter = Atlas::Gateway::DiscordAdapter.new(config: discord_config, bridge: bridge)
    bus = Atlas::Gateway::MissionStatusBus.new(redis_url: nil)
    gateway = described_class.new(
      adapter: adapter,
      handle_message: instance_double(Atlas::Gateway::HandleMessage),
      handle_slash_command: instance_double(Atlas::Gateway::HandleSlashCommand),
      handle_mission_notify: Atlas::Gateway::HandleMissionNotify.new(adapter: adapter),
      mission_status_bus: bus
    )

    gateway.send(:start_mission_status_listener)
    bus.publish(
      mission_id: "mission-1",
      status: "completed",
      channel_id: "chan-9",
      summary: "workflow code_issue completed"
    )

    outbound = bridge.sent.last
    expect(outbound.type).to eq("send_message")
    expect(outbound.payload[:content]).to include("Mission mission-1: completed")
  ensure
    ENV.delete("DISCORD_NOTIFY_CHANNEL")
  end
end
