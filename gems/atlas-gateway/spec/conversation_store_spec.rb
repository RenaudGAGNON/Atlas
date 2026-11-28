# frozen_string_literal: true

require "spec_helper"
require "atlas/gateway"
require "atlas/types"
require "sequel"

RSpec.describe Atlas::Gateway::SequelConversationStore do
  let(:db) { Sequel.sqlite(":memory:") }
  let(:store) { described_class.new(db) }

  it "persists threads, messages, and compress artifacts" do
    thread = store.find_or_create_thread!(
      surface: "web",
      user_id: "u1",
      channel_id: "web-default",
      team: "dev",
      role: "developer"
    )
    expect(thread[:id]).not_to be_nil

    store.append_message!(thread_id: thread[:id], role: "user", content: "hello")
    store.append_message!(thread_id: thread[:id], role: "assistant", content: "hi")
    expect(store.list_messages(thread[:id]).length).to eq(2)

    conversation = store.load_conversation(thread[:id])
    expect(conversation.messages.map { |m| m[:role] }).to include(:user, :assistant)

    result = Atlas::Gateway::ThreadCompressor.new(store: store).call(thread_id: thread[:id], keep_last: 1)
    expect(result).to be_success
    expect(store.list_artifacts(thread[:id]).map { |a| a[:kind] }).to include("compress_summary")
    expect(store.get_thread(thread[:id])[:summary_text]).to include("Compressed")
  end

  it "lists threads grouped by filters" do
    store.find_or_create_thread!(surface: "discord", user_id: "u1", channel_id: "chan-a", role: "architect")
    store.find_or_create_thread!(surface: "web", user_id: "u1", channel_id: "web-default", role: "developer")
    expect(store.list_threads(surface: "web").length).to eq(1)
    expect(store.list_threads(channel_id: "chan-a").length).to eq(1)
  end

  it "sets title from the first user message" do
    thread = store.find_or_create_thread!(
      surface: "web",
      user_id: "u1",
      channel_id: "web-default",
      title: "New chat"
    )
    store.append_message!(thread_id: thread[:id], role: "user", content: "How do I deploy Atlas?")
    expect(store.get_thread(thread[:id])[:title]).to eq("How do I deploy Atlas?")
    store.append_message!(thread_id: thread[:id], role: "user", content: "second message should not rename")
    expect(store.get_thread(thread[:id])[:title]).to eq("How do I deploy Atlas?")
  end

  it "lists archived threads when status is unrestricted" do
    a = store.find_or_create_thread!(surface: "web", user_id: "u1", channel_id: "web-default", title: "A")
    store.archive_thread!(a[:id])
    store.find_or_create_thread!(surface: "web", user_id: "u1", channel_id: "web-default", title: "B")
    expect(store.list_threads(surface: "web", status: "active").length).to eq(1)
    expect(store.list_threads(surface: "web", status: nil).length).to eq(2)
  end

  it "deletes a thread with its messages and artifacts" do
    thread = store.find_or_create_thread!(surface: "web", user_id: "u1", channel_id: "web-default", title: "Gone")
    store.append_message!(thread_id: thread[:id], role: "user", content: "hello")
    store.attach_artifact!(thread_id: thread[:id], kind: "bookmark", payload: { note: "x" })

    deleted = store.delete_thread!(thread[:id])
    expect(deleted[:id]).to eq(thread[:id])
    expect(store.get_thread(thread[:id])).to be_nil
    expect(store.list_messages(thread[:id])).to be_empty
    expect(store.list_artifacts(thread[:id])).to be_empty
    expect(store.delete_thread!("missing")).to be_nil
  end

  it "stores and filters threads by category" do
    a = store.find_or_create_thread!(
      surface: "web", user_id: "u1", channel_id: "web-a", title: "A", category: "Atlas"
    )
    store.archive_thread!(a[:id])
    store.find_or_create_thread!(
      surface: "web", user_id: "u1", channel_id: "web-b", title: "B", category: "billing"
    )
    store.find_or_create_thread!(
      surface: "web", user_id: "u1", channel_id: "web-c", title: "C"
    )

    expect(store.list_threads(surface: "web", category: "Atlas", status: nil).map { |t| t[:title] }).to eq(["A"])
    expect(store.list_threads(surface: "web", category: "billing").map { |t| t[:title] }).to eq(["B"])
    expect(store.list_threads(surface: "web", category: "__uncategorized__").map { |t| t[:title] }).to eq(["C"])

    updated = store.update_thread!(store.list_threads(surface: "web", category: "billing").first[:id], category: "Atlas")
    expect(updated[:category]).to eq("Atlas")
    expect(store.list_threads(surface: "web", category: "Atlas", status: nil).length).to eq(2)
  end

  it "can rebind channel_id when a Discord thread is opened" do
    thread = store.find_or_create_thread!(surface: "discord", user_id: "u1", channel_id: "parent-chan")
    updated = store.update_thread!(thread[:id], channel_id: "discord-thread-9")
    expect(updated[:channel_id]).to eq("discord-thread-9")
    expect(store.list_threads(surface: "discord", channel_id: "discord-thread-9").map { |t| t[:id] }).to eq([thread[:id]])
  end
end
