# frozen_string_literal: true

require "spec_helper"
require "atlas/runtime"
require "tmpdir"
require "fileutils"
require "yaml"
require "sequel"

RSpec.describe Atlas::Runtime::PreLlmRedaction do
  let(:config_root) { Dir.mktmpdir }
  let(:seed) { File.expand_path("../../../../config/privacy.yml", __dir__) }

  before do
    FileUtils.mkdir_p(File.join(config_root, "config"))
    FileUtils.cp(seed, File.join(config_root, "config/privacy.yml"))
    described_class.reset_store!
  end

  after do
    described_class.reset_store!
    FileUtils.remove_entry(config_root)
  end

  def store(db: nil)
    Atlas::Runtime::PrivacyRuleStore.new(config_root: config_root, db: db)
  end

  it "redacts email, iban and api key before llm payload" do
    s = store
    described_class.configure_store!(s)
    payload = {
      messages: [
        { role: "user", content: "mail jane.doe@example.com IBAN FR7630006000011234567890189 key sk-abcdefghijklmnopqrstuvwxyz0123456789" }
      ]
    }
    out = described_class.call(payload)
    text = out[:messages].first[:content]
    expect(text).to include("[REDACTED:email]")
    expect(text).to include("[REDACTED:iban]")
    expect(text).to include("[REDACTED:openai_api_key]")
    expect(text).not_to include("jane.doe@example.com")
    expect(text).not_to include("sk-abcdefghijklmnopqrstuvwxyz0123456789")
  end

  it "skips redaction when disabled" do
    s = store
    s.save!(s.config.merge(enabled: false, store: "file"))
    described_class.configure_store!(s)
    payload = { messages: [{ role: "user", content: "a@b.co" }] }
    expect(described_class.call(payload)[:messages].first[:content]).to eq("a@b.co")
  end

  it "persists rules to sqlite and seeds from file" do
    db = Sequel.sqlite(":memory:")
    s = store(db: db)
    s.save!(s.config.merge(store: "db"))
    s.reload!
    expect(s.store_backend).to eq("db")
    expect(s.rules.map(&:id)).to include("email", "iban", "openai_api_key")
    expect(db[:privacy_rules].count).to be > 5
  end

  it "redacts labeled personal fields" do
    s = store
    redactor = Atlas::Runtime::RedactMessages.new(rules: s.rules, default_replacement: s.default_replacement)
    text = redactor.redact_text("Prénom: Alice\nNom: Dupont\nVille: Lyon\npassword: hunter2hunter2")
    expect(text).to include("[REDACTED:labeled_name]")
    expect(text).to include("[REDACTED:labeled_city]")
    expect(text).to include("[REDACTED:labeled_secret]")
  end

  it "redacts personal profile first/last name without labels" do
    s = store
    s.save!(
      s.config.merge(
        store: "file",
        profile: { first_name: "Renaud", last_name: "Martin", aliases: ["Ren"] }
      )
    )
    described_class.configure_store!(s.reload!)
    payload = {
      messages: [
        { role: "user", content: "Bonjour Renaud Martin, dit aussi Ren — email ok@example.com" }
      ]
    }
    text = described_class.call(payload)[:messages].first[:content]
    expect(text).to include("[REDACTED:profile_full_name]")
    expect(text).to include("[REDACTED:profile_alias_4]")
    expect(text).not_to include("Renaud Martin")
    expect(text).not_to include(" Ren ")
    expect(text).to include("[REDACTED:email]")
  end

  it "reveals profile tokens in LLM output for display" do
    s = store
    s.save!(
      s.config.merge(
        store: "file",
        profile: { first_name: "Renaud", last_name: "Martin", aliases: [] }
      )
    )
    described_class.configure_store!(s.reload!)
    raw = "Hello [REDACTED:profile_first_name] [REDACTED:profile_last_name] — keep [REDACTED:email]"
    out = Atlas::Runtime::PostLlmReveal.reveal_text(raw)
    expect(out).to eq("Hello Renaud Martin — keep [REDACTED:email]")
    expect(Atlas::Runtime::PostLlmReveal.call({ content: raw })[:content]).to include("Renaud")
  end

  it "persists profile to sqlite" do
    db = Sequel.sqlite(":memory:")
    s = store(db: db)
    s.save!(
      s.config.merge(
        store: "db",
        profile: { first_name: "Alice", last_name: "Dupont", aliases: ["A."] }
      )
    )
    s.reload!
    expect(s.profile.first_name).to eq("Alice")
    expect(s.profile.last_name).to eq("Dupont")
    expect(s.effective_rules.map(&:id)).to include("profile_first_name", "profile_last_name", "profile_full_name")
    expect(JSON.parse(db[:privacy_settings].first[:profile_json])["first_name"]).to eq("Alice")
  end
end
