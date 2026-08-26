# frozen_string_literal: true
module App
  module Models
    class User
      def self.table_name = "users"
      def id = @id
    end
  end
end
