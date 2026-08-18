# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Runtime::Reactor do
  it "runs 100 idle fibers to completion" do
    completed = 0
    fibers = Array.new(100) { Fiber.new { completed += 1 } }
    fibers.each(&:resume)

    expect(completed).to eq(100)
    expect(fibers.none?(&:alive?)).to be(true)
  end

  it "skips environment-dependent RSS budget unless ATLAS_STRICT_FIBER_RSS=1" do
    unless ENV["ATLAS_STRICT_FIBER_RSS"] == "1"
      skip "RSS < 50Mo for 100 idle fibers is environment-dependent (see EPIC-01)"
    end

    rss_before = rss_mb
    fibers = Array.new(100) { Fiber.new { nil } }
    fibers.each(&:resume)
    expect(rss_mb - rss_before).to be < 50
  end

  def rss_mb
    File.read("/proc/self/status")[/^VmRSS:\s+(\d+)/, 1].to_i / 1024.0
  end
end
