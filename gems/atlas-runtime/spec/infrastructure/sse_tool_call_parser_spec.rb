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

  it "aggregates multiple tool_calls by index without losing slots" do
    parser.feed(
      choices: [{
        delta: {
          tool_calls: [
            { index: 0, id: "c0", function: { name: "echo", arguments: "{\"message\":\"a\"}" } },
            { index: 1, id: "c1", function: { name: "echo", arguments: "{\"message\":" } }
          ]
        }
      }]
    )
    parser.feed(
      choices: [{
        delta: {
          tool_calls: [
            { index: 1, function: { arguments: "\"b\"}" } }
          ]
        }
      }]
    )

    expect(parser.tool_calls).to eq([
                                      { id: "c0", name: "echo", arguments: "{\"message\":\"a\"}" },
                                      { id: "c1", name: "echo", arguments: "{\"message\":\"b\"}" }
                                    ])
  end

  it "captures usage from a final SSE chunk without deltas" do
    parser.feed(
      choices: [],
      usage: { prompt_tokens: 12, completion_tokens: 3, total_tokens: 15 }
    )
    expect(parser.usage[:prompt_tokens]).to eq(12)
    expect(parser.usage[:completion_tokens]).to eq(3)
  end
end
