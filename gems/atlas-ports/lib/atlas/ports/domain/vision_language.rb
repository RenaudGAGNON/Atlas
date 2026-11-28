# frozen_string_literal: true

module Atlas
  module Ports
    # Lightweight vision-language port — image bytes in, text description / answer out.
    module VisionLanguage
      def describe(image:, filename:, content_type: nil, prompt: nil)
        raise NotImplementedError, "#{self.class}#describe"
      end

      def answer(image:, question:, filename: nil, content_type: nil)
        describe(
          image: image,
          filename: filename.to_s.empty? ? "image.png" : filename,
          content_type: content_type,
          prompt: question
        )
      end
    end
  end
end
