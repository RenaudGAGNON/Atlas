# frozen_string_literal: true

module Atlas
  module Memory
    class ReciprocalRankFusion
      DEFAULT_K = 60

      def initialize(k_offset: DEFAULT_K)
        @k_offset = k_offset
      end

      def merge(*ranked_lists, limit:)
        scores = Hash.new(0.0)
        items = {}

        ranked_lists.each do |list|
          Array(list).each_with_index do |item, index|
            id = item[:id] || item["id"]
            next if id.nil?

            scores[id] += 1.0 / (@k_offset + index + 1)
            items[id] ||= item
          end
        end

        scores.sort_by { |_, score| -score }.first(limit).map { |id, _| items[id] }
      end
    end
  end
end
