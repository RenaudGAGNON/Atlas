# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Tools::Desktop::X11Driver do
  def runner_for(which_map:, commands: {})
    lambda do |argv|
      cmd = argv[0]
      if cmd == "which"
        which_map.fetch(argv[1], false) ? [0, "/usr/bin/#{argv[1]}"] : [1, ""]
      elsif commands.key?(argv)
        commands[argv]
      else
        # allow matching by first tokens
        key = commands.keys.find { |k| k.is_a?(Array) && argv[0, k.size] == k }
        key ? commands[key] : [1, "unexpected: #{argv.inspect}"]
      end
    end
  end

  it "is available with DISPLAY and import" do
    env = { "DISPLAY" => ":0" }
    driver = described_class.new(env: env, runner: runner_for(which_map: { "import" => true, "xdotool" => false }))
    expect(driver.available?).to be(true)
    expect(driver.capabilities).to eq([:screenshot])
  end

  it "is unavailable without DISPLAY" do
    driver = described_class.new(env: {}, runner: runner_for(which_map: { "import" => true }))
    expect(driver.available?).to be(false)
  end

  it "captures a screenshot via import" do
    env = { "DISPLAY" => ":0" }
    png = "\x89PNG\r\n\x1a\n" + ("x" * 32)
    runner = lambda do |argv|
      if argv[0] == "which"
        argv[1] == "import" ? [0, "/usr/bin/import"] : [1, ""]
      elsif argv[0] == "import"
        File.binwrite(argv.last, png)
        [0, ""]
      else
        [1, "no"]
      end
    end
    driver = described_class.new(env: env, runner: runner)
    result = driver.screenshot
    expect(result[:ok]).to be(true)
    expect(result[:bytes]).to eq(png.bytesize)
    expect(result[:base64]).to be_a(String)
    expect(result[:backend]).to eq("x11")
  end

  it "requires xdotool for click" do
    driver = described_class.new(
      env: { "DISPLAY" => ":0" },
      runner: runner_for(which_map: { "import" => true, "xdotool" => false })
    )
    expect(driver.click(x: 1, y: 2)[:ok]).to be(false)
  end

  it "clicks with xdotool" do
    runner = runner_for(
      which_map: { "import" => true, "xdotool" => true },
      commands: { %w[xdotool mousemove --sync 10 20 click 1] => [0, ""] }
    )
    driver = described_class.new(env: { "DISPLAY" => ":0" }, runner: runner)
    expect(driver.click(x: 10, y: 20)[:ok]).to be(true)
  end
end

RSpec.describe Atlas::Tools::Desktop do
  it "resolves NullDriver when forced" do
    driver = described_class.resolve(env: { "ATLAS_DESKTOP_DRIVER" => "null", "DISPLAY" => ":0" })
    expect(driver).to be_a(Atlas::Tools::Desktop::NullDriver)
  end

  it "resolves X11Driver when forced" do
    driver = described_class.resolve(env: { "ATLAS_DESKTOP_DRIVER" => "x11", "DISPLAY" => ":0" })
    expect(driver).to be_a(Atlas::Tools::Desktop::X11Driver)
  end
end
