# frozen_string_literal: true
module App
  module Models
    class Order
      def self.table_name = "orders"
      def id = @id
    end
  end
end
