# frozen_string_literal: true

require "sequel"
require "atlas/runtime/infrastructure/sequel_support"

RSpec.describe Atlas::Runtime::SequelSupport do
  it "does not load pg_json for sqlite" do
    db = Sequel.sqlite
    allow(db).to receive(:extension)

    described_class.enable_postgres_json!(db)

    expect(db).not_to have_received(:extension)
  end

  it "enables pg_jsonb helpers for postgres" do
    db = instance_double(Sequel::Database, database_type: :postgres)
    allow(db).to receive(:extension)

    described_class.enable_postgres_json!(db)

    expect(Sequel).to respond_to(:pg_jsonb)
    expect(db).to have_received(:extension).with(:pg_json)
  end
end
