# frozen_string_literal: true

require "spec_helper"
require "rake"

load File.expand_path("../lib/tasks/architecture.rake", __dir__)

RSpec.describe ArchitectureChecker do
  let(:gems_root) { File.expand_path("../gems", __dir__) }

  it "resolves existing gem lib directories under gems/" do
    types_lib = described_class.new.gem_lib_dir("atlas-types")
    expect(types_lib).to eq(File.join(gems_root, "atlas-types", "lib"))
    expect(File.directory?(types_lib)).to be(true)
  end

  it "lists every atlas gem under gems/" do
    gem_dirs = Dir.children(gems_root).select do |name|
      name.start_with?("atlas") && File.directory?(File.join(gems_root, name))
    end
    expect(described_class::RULES.keys).to match_array(gem_dirs)
  end

  it "reports no boundary violations" do
    expect(described_class.new.call).to eq([])
  end
end
