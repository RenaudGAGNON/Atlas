# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Discord gateway subprocess integration", :integration do
  let(:worker_path) { File.expand_path("support/fake_discord_worker.rb", __dir__) }
  let(:config) do
    Atlas::Gateway::ConfigLoader::DiscordConfig.new(
      token_env: "DISCORD_BOT_TOKEN",
      allowed_users: ["user-1"],
      pairing_enabled: true,
      pairing_code: "TEST",
      worker_script: worker_path
    )
  end

  def build_adapter
    ENV["DISCORD_BOT_TOKEN"] = "test-token"
    Atlas::Gateway::DiscordAdapter.new(config: config, config_root: Dir.pwd, worker_script: worker_path)
  end

  after do
    ENV.delete("DISCORD_BOT_TOKEN")
  end

  it "receives ready and injected events from fake worker" do
    adapter = build_adapter
    adapter.start

    ready = nil
    20.times do
      event = adapter.read_event(timeout: 0.2)
      ready = event if event&.type == "ready"
      break if ready
    end

    expect(ready).not_to be_nil
    expect(ready.payload[:bot_id]).to eq("fake-bot")

    adapter.bridge.send(
      Atlas::Gateway::ProtocolMessage.new(
        type: "inject",
        payload: {
          event: {
            type: "message_received",
            user_id: "user-1",
            channel_id: "ch-1",
            content: "ping"
          }
        }
      )
    )

    event = nil
    20.times do
      event = adapter.read_event(timeout: 0.2)
      break if event&.type == "message_received"
    end

    expect(event.payload[:content]).to eq("ping")
    adapter.stop
  end
end

RSpec.describe Atlas::Gateway::SubprocessBridge do
  let(:worker_path) { File.expand_path("support/fake_discord_worker.rb", __dir__) }

  it "respawns worker after crash" do
    received = Queue.new
    bridge = described_class.new(
      command: [RbConfig.ruby, worker_path],
      env: { "DISCORD_BOT_TOKEN" => "test" },
      max_restarts: 2,
      restart_delay: 0.01,
      on_message: ->(msg) { received << msg }
    )

    bridge.start
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1.0
    sleep 0.01 until bridge.alive? || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
    first_pid = bridge.pid

    bridge.send(Atlas::Gateway::ProtocolMessage.new(type: "crash", payload: {}))
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1.0
    sleep 0.01 until (bridge.restart_count >= 1 && bridge.pid != first_pid) ||
                     Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

    expect(bridge.restart_count).to be >= 1
    expect(bridge.pid).not_to eq(first_pid)
  ensure
    bridge&.stop
  end
end
