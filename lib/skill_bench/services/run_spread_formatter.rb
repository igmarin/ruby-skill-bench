# frozen_string_literal: true

require 'cgi'
require_relative 'formatting_helpers'

module SkillBench
  module Services
    # Formats the spread of a repeated eval (`response[:runs]` from {RepeatRunnerService})
    # for the human, HTML, JUnit and batch outputs.
    class RunSpreadFormatter
      extend FormattingHelpers

      # Formats the runs section of the human report.
      #
      # @param runs [Hash] Spread and failures of a repeated eval.
      # @return [String] Mean/min/max table followed by one line per failed run.
      def self.format(runs)
        rows = rows(runs)
        lines = ["  === RUNS (#{completion(runs)}) ==="]
        lines << table_line('', %w[MEAN MIN MAX]) unless rows.empty?
        lines.concat(rows.map { |label, *cells| table_line(label, cells) })
        lines.concat(failures(runs).map { |failure| "  #{failure}" })
        lines.join("\n")
      end

      # Formats the runs as one line, for batch and JUnit output.
      #
      # @param runs [Hash] Spread and failures of a repeated eval.
      # @return [String] Single-line summary.
      def self.summary(runs)
        spread = rows(runs).map { |label, mean, min, max| "#{label.downcase} #{mean} (#{min} to #{max})" }
        [completion(runs), *spread, *failures(runs)].join('; ')
      end

      # Formats the runs section of the HTML report.
      #
      # @param runs [Hash] Spread and failures of a repeated eval.
      # @return [String] HTML section with every value escaped.
      def self.html(runs)
        rows = rows(runs).map { |cells| html_row(cells, 'td') }
        table = ['<table>', '<thead>', html_row(%w[Total Mean Min Max], 'th'), '</thead>', '<tbody>', *rows, '</tbody>', '</table>']
        failures = failures(runs).map { |failure| %(<p class="error">#{CGI.escapeHTML(failure)}</p>) }
        ['<section class="runs">', "<h2>#{completion(runs)}</h2>", *(table unless rows.empty?), *failures, '</section>'].join("\n")
      end

      # Builds one row per measured total, empty when no run completed.
      #
      # @param runs [Hash] Spread and failures of a repeated eval.
      # @return [Array<Array>] Rows of label, mean, min and max.
      def self.rows(runs)
        return [] unless runs[:delta]

        [
          ['Baseline', *runs[:baseline].values_at(:mean, :min, :max)],
          ['Context', *runs[:context].values_at(:mean, :min, :max)],
          ['Delta', *runs[:delta].values_at(:mean, :min, :max).map { |delta| delta_str(delta) }]
        ]
      end

      # Counts the completed runs.
      #
      # @param runs [Hash] Spread and failures of a repeated eval.
      # @return [String] For example "2 of 3 runs completed".
      def self.completion(runs)
        "#{runs[:completed]} of #{runs[:requested]} runs completed"
      end

      # Describes every failed run.
      #
      # @param runs [Hash] Spread and failures of a repeated eval.
      # @return [Array<String>] One line per failed run.
      def self.failures(runs)
        runs[:failures].map { |failure| "Run #{failure[:run]} failed: #{failure[:message]}" }
      end

      private_class_method def self.html_row(cells, tag)
        "<tr>#{cells.map { |cell| "<#{tag}>#{CGI.escapeHTML(cell.to_s)}</#{tag}>" }.join}</tr>"
      end

      private_class_method def self.table_line(label, cells)
        mean, min, max = cells
        Kernel.format('  %<label>-24s %<mean>9s %<min>9s %<max>7s', label: label, mean: mean, min: min, max: max)
      end
    end
  end
end
