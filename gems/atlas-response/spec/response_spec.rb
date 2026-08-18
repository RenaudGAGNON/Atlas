# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe Atlas::Response do
  it "builds text responses with codes" do
    response = described_class.build do |r|
      r.text "Done."
      r.code Atlas::Response::Codes::SUCCESS, details: { lines: 42 }
    end

    expect(response.text_content).to eq("Done.")
    expect(response.code).to eq(:SUCCESS)
    expect(response.details[:lines]).to eq(42)
  end

  it "renders for CLI and JSON log" do
    response = described_class.text("hello")
    cli = Atlas::Response::CLIRenderer.new.render(response)
    log = Atlas::Response::LogRenderer.new.render(response, extra: { tool: "echo" })

    expect(cli).to include("hello")
    expect(cli).to include("SUCCESS")
    expect(log).to include('"tool":"echo"')
  end

  it "builds a web_view response from HTML" do
    response = described_class.web_view(html_or_path: "<p>mission</p>")
    expect(response.kind).to eq(:web_view)
    expect(response.web_view_html).to include("mission")
    expect(Atlas::Response::WebViewRenderer.new.render(response)).to include("<p>mission</p>")
  end

  it "loads web_view HTML from a file path" do
    path = File.join(Dir.mktmpdir("atlas-response"), "view.html")
    File.write(path, "<h1>from file</h1>")
    response = described_class.web_view(html_or_path: path)
    expect(response.kind).to eq(:web_view)
    expect(response.web_view_html).to include("from file")
  end
end
