# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Gateway::HandleMissionNotify do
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
end

RSpec.describe Atlas::Gateway::StartGateway do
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
end
