# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "atlas/plugin/codegraph"

RSpec.describe Atlas::Plugin::Codegraph::Indexer do
  it "indexes classes, modules, and methods into a JSON graph" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "widget.rb"), <<~RUBY)
        module UI
          class Widget
            def draw
            end

            def self.build
            end
          end
        end
      RUBY

      graph = described_class.new(root: dir).write!
      names = graph[:nodes].map { |node| node[:name] }
      expect(names).to include("widget.rb", "UI", "UI::Widget", "draw", "self.build")
      expect(graph[:edges]).not_to be_empty
      expect(File).to exist(graph[:path])
    end
  end
end

RSpec.describe Atlas::Plugin::Codegraph::Query do
  it "looks up nodes by name" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "box.rb"), "class Box; def pack; end; end\n")
      graph = Atlas::Plugin::Codegraph::Indexer.new(root: dir).write!
      result = described_class.new(path: graph[:path]).call(name: "Box")
      expect(result[:count]).to be >= 1
      expect(result[:hits].map { |hit| hit[:name] }).to include("Box")
    end
  end
end
