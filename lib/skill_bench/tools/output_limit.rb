# frozen_string_literal: true

require_relative '../constants'

module SkillBench
  module Tools
    # Limits how much text one tool result sends to the model.
    module OutputLimit
      # Returns the text to show for output of which only the start was kept.
      #
      # Output within the limit is returned as it is. Longer output loses a character
      # split by the cut, has its other bytes that are not UTF-8 replaced by U+FFFD,
      # and gets a last line with the original size.
      #
      # @param head [String, nil] The first bytes, at most `MAX_OUTPUT_BYTES`; nil when there were none.
      # @param size [Integer] The original size in bytes.
      # @return [String] The text, in the default external encoding like a plain read.
      def self.cut(head, size)
        text = head.to_s.dup
        limit = Constants::Tools::MAX_OUTPUT_BYTES
        return text.force_encoding(Encoding.default_external) if size <= limit

        # A split character is the last thing scrub replaces.
        kept = text.force_encoding(Encoding::UTF_8).scrub.delete_suffix("\uFFFD")
        "#{kept}\n[truncated: first #{limit} of #{size} bytes shown]".force_encoding(Encoding.default_external)
      end
    end
  end
end
