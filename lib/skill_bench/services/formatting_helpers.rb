# frozen_string_literal: true

module SkillBench
  module Services
    # Shared string-formatting utilities used across output formatters.
    module FormattingHelpers
      module_function

      # Converts a snake_case name to Title Case.
      #
      # @param name [String, Symbol] The dimension name.
      # @return [String] Human-readable name.
      def humanize(name)
        name.to_s.split('_').map(&:capitalize).join(' ')
      end

      # Formats a numeric delta with a +/- sign.
      #
      # @param delta [Numeric] The delta value.
      # @return [String] Formatted delta string.
      def delta_str(delta)
        delta >= 0 ? "+#{delta.abs}" : delta.to_s
      end

      # Returns the total delta shown in a report.
      #
      # The deltas are rounded one by one, so their sum can drift from the
      # total delta that decides the verdict.
      #
      # @param report [SkillBench::DeltaReport] The delta report.
      # @return [Numeric] The total delta.
      def total_delta(report)
        report.total_delta
      end

      # Truncates a string to a maximum length with ellipsis.
      #
      # @param text [String] The text to truncate.
      # @param max_length [Integer] Maximum length.
      # @return [String] Truncated text.
      def truncate(text, max_length)
        return text if text.length <= max_length

        "#{text[0...max_length]}..."
      end

      # Reads a value as UTF-8 and replaces the bytes that are not valid. A path or an
      # error message can be marked as another encoding, or hold any bytes.
      #
      # @param value [Object] The value to read.
      # @return [String] The value as valid UTF-8.
      def valid_text(value)
        value.to_s.dup.force_encoding(Encoding::UTF_8).scrub
      end

      # Describes the runs of a result that hit the step limit.
      #
      # @param result [Hash] Eval result envelope; reads :cut_off.
      # @return [String, nil] The note, or nil when every run finished.
      def cut_off_note(result)
        runs = Array(result[:cut_off])
        "Cut off at the step limit (max_iterations): #{runs.join(', ')}" unless runs.empty?
      end

      # Returns the Unicode arrow icon for a trend direction.
      #
      # @param direction [Symbol] :improved, :regressed, or :unchanged.
      # @return [String] Arrow icon.
      def trend_icon(direction)
        { improved: '↑', regressed: '↓', unchanged: '→' }.fetch(direction, '?')
      end
    end
  end
end
