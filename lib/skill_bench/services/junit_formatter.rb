# frozen_string_literal: true

require 'cgi'
require_relative 'formatting_helpers'
require_relative 'run_spread_formatter'

module SkillBench
  module Services
    # Formats evaluation results as JUnit XML for CI consumption.
    #
    # Two entry points share the same per-result verdict/score logic:
    # {.format} emits a single-result suite (one <testcase>), while
    # {.format_batch} aggregates many results into one suite so a batch
    # `skill-bench run --all` produces a single JUnit artifact.
    class JUnitFormatter
      # classname attribute applied to every emitted <testcase>.
      CLASSNAME = 'SkillBench'

      # Format a single result as a JUnit XML document.
      #
      # Supports both legacy format (result[:pass]) and modern DeltaReport format.
      #
      # @param result [Hash] Eval result.
      # @return [String] JUnit XML-formatted string.
      def self.format(result)
        suite([result])
      end

      # Format an aggregate batch envelope as one JUnit XML document.
      #
      # Emits a single <testsuite> with one <testcase> per result, adding a
      # <failure> child for every failing eval.
      #
      # @param aggregate [Hash] Aggregate envelope with a :results array.
      # @return [String] JUnit XML-formatted string.
      def self.format_batch(aggregate)
        suite(aggregate[:results] || [])
      end

      # Builds a <testsuite> wrapping one <testcase> per result.
      #
      # @param results [Array<Hash>] Per-eval result envelopes.
      # @return [String] JUnit XML-formatted string.
      def self.suite(results)
        failures = results.count { |result| !passing?(result) }
        cases = results.map { |result| testcase(result) }.join("\n")
        <<~XML
          <?xml version="1.0"?>
          <testsuite name="#{CLASSNAME}" tests="#{results.size}" failures="#{failures}">
          #{cases}
          </testsuite>
        XML
      end
      private_class_method :suite

      # Renders one <testcase> element (indented two spaces) for a result.
      #
      # @param result [Hash] A single-eval result envelope.
      # @return [String] A <testcase> XML fragment.
      def self.testcase(result)
        name = CGI.escapeHTML(xml_text(result[:eval_name]))
        children = [failure(result), system_out(result)].compact
        return %(  <testcase name="#{name}" classname="#{CLASSNAME}"/>) if children.empty?

        [
          %(  <testcase name="#{name}" classname="#{CLASSNAME}">),
          *children,
          '  </testcase>'
        ].join("\n")
      end
      private_class_method :testcase

      # Renders the <failure> child of a failing result. A run that failed with an error
      # includes its message instead of its scores.
      #
      # @param result [Hash] A single-eval result envelope.
      # @return [String, nil] A <failure> XML fragment, or nil when the eval passed.
      def self.failure(result)
        return if passing?(result)

        error = xml_text(result.dig(:response, :error, :message))
        unless error.empty?
          escaped = CGI.escapeHTML(error)
          return %(    <failure message="#{escaped}">#{escaped}</failure>)
        end

        %(    <failure message="#{CGI.escapeHTML(xml_text(verdict_reason(result)))}">Eval failed</failure>)
      end
      private_class_method :failure

      # Renders the cut-off note and the spread of a repeated eval as one <system-out> child.
      #
      # @param result [Hash] A single-eval result envelope.
      # @return [String, nil] A <system-out> XML fragment, or nil when there is neither.
      def self.system_out(result)
        runs = result.dig(:response, :runs)
        parts = [FormattingHelpers.cut_off_note(result), runs && RunSpreadFormatter.summary(runs)].compact
        return if parts.empty?

        # Provider error text can hold control characters, which XML forbids.
        text = xml_text(parts.join('; '))
        "    <system-out>#{CGI.escapeHTML(text)}</system-out>"
      end
      private_class_method :system_out

      # Reads a value as UTF-8 and removes the control characters that XML forbids.
      #
      # @param value [Object] The value to clean
      # @return [String] The text without forbidden control characters
      def self.xml_text(value)
        FormattingHelpers.valid_text(value).gsub(/[\x00-\x08\x0B\x0C\x0E-\x1F]/, '')
      end
      private_class_method :xml_text

      # Whether a result passed (DeltaReport verdict or legacy :pass).
      #
      # @param result [Hash] A single-eval result envelope.
      # @return [Boolean] true when the eval passed.
      def self.passing?(result)
        report = result.dig(:response, :report)
        report.respond_to?(:verdict) ? report.verdict : result[:pass]
      end
      private_class_method :passing?

      # Names the values that decided the verdict of a failing eval.
      #
      # @param result [Hash] A single-eval result envelope.
      # @return [String] Score, thresholds, delta and provider, or only the score of a legacy result.
      def self.verdict_reason(result)
        report = result.dig(:response, :report)
        return "Score: #{result[:score]}" unless report

        criteria = report.criteria
        delta = FormattingHelpers.delta_str(FormattingHelpers.total_delta(report))
        [
          "Score: #{report.context_total}",
          "threshold: #{criteria.pass_threshold}",
          "delta: #{delta}",
          "minimum delta: #{criteria.minimum_delta}",
          "provider: #{result[:provider_name]}"
        ].join(', ')
      end
      private_class_method :verdict_reason
    end
  end
end
