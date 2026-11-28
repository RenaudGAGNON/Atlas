# frozen_string_literal: true

module Atlas
  module Ports
    # Lightweight STT port — audio bytes in, transcript text out.
    module SpeechToText
      def transcribe(audio:, filename:, content_type: nil, language: nil)
        raise NotImplementedError, "#{self.class}#transcribe"
      end
    end
  end
end
