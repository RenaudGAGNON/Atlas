# frozen_string_literal: true

require "json"
require "securerandom"
require "time"

module Atlas
  module Events
    class Base < Dry::Struct
      transform_keys(&:to_sym)

      attribute(:event_id, Types::String.default { SecureRandom.uuid })
      attribute(:occurred_at, Types::Time.default { Time.now.utc })

      def self.event_name
        name.split("::").last
      end

      def self.symbol_attributes
        []
      end

      def to_h
        super.transform_keys(&:to_s).transform_values { |v| serialize_value(v) }
      end

      def to_json(*)
        to_h.to_json(*)
      end

      def self.from_json(json)
        data = JSON.parse(json, symbolize_names: true)
        symbol_attributes.each do |key|
          data[key] = data[key].to_sym if data[key].is_a?(String)
        end
        data[:occurred_at] = Time.parse(data[:occurred_at]) if data[:occurred_at].is_a?(String)
        new(data)
      end

      def self.serialize_value(value)
        case value
        when Time then value.utc.iso8601(6)
        when Atlas::Types::FrozenStringId then value.to_s
        else value
        end
      end

      def serialize_value(value)
        self.class.serialize_value(value)
      end
    end
  end
end
