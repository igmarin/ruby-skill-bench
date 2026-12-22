# frozen_string_literal: true

require_relative 'formatting_helpers'

module SkillBench
  module Services
    # Formats an agent's tool calls as a short, ordered log for the judge.
    class ToolLogFormatter
      # Longest argument shown.
      MAX_ARGUMENT_LENGTH = 160

      # Most calls shown. Longer logs keep the first and last half.
      MAX_ENTRIES = 60

      # Formats the log, one numbered line per call.
      #
      # @param entries [Array<Hash>] Entries with :tool, :argument and :status, plus :turn in a multi-turn run.
      # @param blinder [SkillBench::Services::SkillBlinder] Hides the skill's identity.
      # @return [String] The log, or an empty string when there were no calls.
      def self.format(entries, blinder)
        lines = entries.reject { |entry| blinder.reveals_skill?(entry) }.each_with_index.map do |entry, index|
          "#{index + 1}. #{describe(entry, blinder)}"
        end
        shorten(lines).join("\n")
      end

      # Describes one call. The status comes first and whitespace is collapsed, so
      # an argument can fake neither a status nor another line.
      #
      # @param entry [Hash] Entry with :tool, :argument and :status.
      # @param blinder [SkillBench::Services::SkillBlinder] Hides the skill's identity.
      # @return [String] The description.
      def self.describe(entry, blinder)
        argument = blinder.neutralize(entry[:argument]).gsub(/[[:space:][:cntrl:]]+/, ' ').strip
        turn = entry[:turn]
        "#{"[turn #{turn}] " if turn}[#{entry[:status]}] #{entry[:tool]} #{FormattingHelpers.truncate(argument, MAX_ARGUMENT_LENGTH)}".rstrip
      end
      private_class_method :describe

      # Replaces the middle of a long log with a count.
      #
      # @param lines [Array<String>] The log lines.
      # @return [Array<String>] At most MAX_ENTRIES lines plus the count.
      def self.shorten(lines)
        omitted = lines.size - MAX_ENTRIES
        return lines unless omitted.positive?

        half = MAX_ENTRIES / 2
        [*lines.first(half), "(#{omitted} calls not shown)", *lines.last(half)]
      end
      private_class_method :shorten
    end
  end
end
