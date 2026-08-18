# frozen_string_literal: true

require "spec_helper"
require "sequel"

RSpec.shared_context "mission database" do
  let(:db) { Atlas::Mission::MissionDb.migrate!(Sequel.sqlite(":memory:")) }
end
