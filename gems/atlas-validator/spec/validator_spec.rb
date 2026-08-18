# frozen_string_literal: true

require "tempfile"
require "fileutils"
require "redis"

require "spec_helper"

RSpec.describe Atlas::Validator::ValidateRegistry do
  it "passes for default tool registry" do
    result = described_class.new.call
    expect(result).to be_success
  end
end

RSpec.describe Atlas::Validator::ValidateTools do
  it "fails when secrets are detected" do
    file = Tempfile.new(["bad_tool", ".rb"])
    file.write('API_KEY = "sk-abcdefghijklmnopqrstuvwxyz123456"')
    file.close

    result = described_class.new.call(paths: [file.path])
    expect(result).to be_failure
  ensure
    file.unlink
  end
end

RSpec.describe Atlas::Validator::RedisReloadPublisher do
  it "uses in-memory backend when REDIS_URL unset" do
    publisher = described_class.new(redis_url: nil)
    count = publisher.publish(kind: "tools")
    expect(count).to eq(1)
  end

  it "PUBLISHes on a Redis client when REDIS_URL is set" do
    redis = instance_double(Redis, publish: 1)
    allow(Redis).to receive(:new).and_return(redis)

    publisher = described_class.new(redis_url: "redis://localhost:6379/0", profile: "test")
    publisher.publish(kind: "tools")

    expect(Redis).to have_received(:new).with(url: "redis://localhost:6379/0")
    expect(redis).to have_received(:publish).with(
      "atlas:test:reload:tools",
      a_string_including('"kind":"tools"')
    )
  end
end

RSpec.describe Atlas::Validator::FileWatcher do
  it "detects mtime changes via poll" do
    dir = Dir.mktmpdir
    path = File.join(dir, "tool.rb")
    File.write(path, "# v1")
    watcher = described_class.new(paths: [dir], interval: 0)

    previous = watcher.snapshot
    File.write(path, "# v2")
    File.utime(Time.now + 2, Time.now + 2, path)
    current, changed = watcher.poll(previous)

    expect(changed).to be(true)
    expect(current[path]).not_to eq(previous[path])
  ensure
    FileUtils.rm_rf(dir)
  end
end
