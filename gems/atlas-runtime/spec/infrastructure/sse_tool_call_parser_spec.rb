# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Runtime::SseToolCallParser do
  subject(:parser) { described_class.new }

  it "accumulates content deltas incrementally" do
    parser.feed({ type: :content, text: "Hello " })
    parser.feed({ type: :content, text: "world" })
    expect(parser.content).to eq("Hello world")
  end

  it "parses incremental tool call arguments from SSE chunks" do
    parser.feed(
      choices: [{
        delta: {
          tool_calls: [{
            index: 0,
            id: "call_abc",
            function: { name: "echo", arguments: "{\"msg\":" }
          }]
        }
      }]
    )
    parser.feed(
      choices: [{
        delta: {
          tool_calls: [{
            index: 0,
            function: { arguments: "\"hi\"}" }
          }]
        }
      }]
    )

    expect(parser.tool_calls).to eq([
                                      {
                                        id: "call_abc",
                                        name: "echo",
                                        arguments: "{\"msg\":\"hi\"}"
                                      }
                                    ])
  end
end
