# frozen_string_literal: true

require 'json'
require_relative '../delta_report'
require_relative '../output_formatter'
require_relative '../version'
require_relative 'formatting_helpers'
require_relative 'json_formatter'

module SkillBench
  module Services
    # Builds a compact JSON summary of a batch run for CI gating.
    #
    # Surfaces the aggregate pass/fail counts plus rolled-up token and cost
    # usage, the single worst skill-vs-baseline delta across the batch and the
    # verdict and scores of each eval, so a CI job can gate on (and archive) one machine-readable artifact.
    class SummaryFormatter
      # Format an aggregate batch envelope as a pretty JSON summary string.
      #
      # @param aggregate [Hash] Aggregate envelope with :results and :summary.
      # @return [String] Pretty-printed JSON summary.
      def self.format(aggregate)
        new(aggregate).format
      end

      # @param aggregate [Hash] Aggregate envelope with :results and :summary.
      def initialize(aggregate)
        @results = aggregate[:results] || []
        @summary = aggregate[:summary] || {}
      end

      # Builds the JSON summary document.
      #
      # @return [String] Pretty-printed JSON summary.
      def format
        JSON.pretty_generate(
          passed: summary[:passed],
          failed: summary[:failed],
          total: summary[:total],
          tokens: total_tokens,
          cost: total_cost,
          worst_delta: worst_delta,
          cut_off: cut_off_evals,
          evals: evals,
          **failed_with_error,
          **repeated_runs,
          model: model,
          gem_version: VERSION,
          schema_version: JsonFormatter::SCHEMA_VERSION
        )
      end

      private

      attr_reader :results, :summary

      # The model of the batch. All its evals use the same configuration.
      #
      # @return [String, nil] The model, or nil when no result has one.
      def model
        results.filter_map { |result| result[:model] }.first
      end

      # Names the evals where a run hit the step limit.
      #
      # @return [Array<String>] Eval names.
      def cut_off_evals
        results.reject { |result| Array(result[:cut_off]).empty? }.map { |result| eval_name(result) }
      end

      # Lists the verdict and scores of every eval. The scores of a repeated eval are
      # means; an eval that failed with an error has none.
      #
      # @return [Array<Hash>] One entry per result, in result order.
      def evals
        results.map do |result|
          report = result.dig(:response, :report)
          {
            eval_name: eval_name(result),
            verdict: SkillBench::OutputFormatter.verdict(result),
            baseline_total: report&.baseline_total,
            context_total: report&.context_total,
            delta: delta_entry(result)&.fetch(:delta)
          }
        end
      end

      # Lists the evals that failed with an error, such as an invalid file, and why.
      #
      # @return [Hash] {:errors} with one entry per eval, or empty when there are none.
      def failed_with_error
        entries = results.filter_map do |result|
          message = result.dig(:response, :error, :message)
          { eval_name: eval_name(result), message: FormattingHelpers.valid_text(message) } if message
        end
        entries.empty? ? {} : { errors: entries }
      end

      # Sums total_tokens across every result, treating missing usage as 0.
      #
      # @return [Integer] Aggregate token count.
      def total_tokens
        results.sum { |result| tokens_for(result) }
      end

      # Reads a single result's total token count.
      #
      # @param result [Hash] A single-eval result envelope.
      # @return [Integer] total_tokens, or 0 when absent.
      def tokens_for(result)
        tokens = result[:tokens] || {}
        tokens[:total_tokens] || tokens['total_tokens'] || 0
      end

      # Sums non-nil per-result costs.
      #
      # @return [Float, nil] Total cost, or nil when no result reports a cost.
      def total_cost
        costs = results.filter_map { |result| result[:cost] }
        costs.empty? ? nil : costs.sum.round(6)
      end

      # Finds the eval with the smallest skill-vs-baseline delta.
      #
      # @return [Hash, nil] {:eval_name, :delta} for the worst eval, or nil
      #   when no result carries a delta report.
      def worst_delta
        scored = results.filter_map { |result| delta_entry(result) }
        scored.min_by { |entry| entry[:delta] }
      end

      # Builds a {eval_name, delta} entry for a result with a delta report.
      #
      # @param result [Hash] A single-eval result envelope.
      # @return [Hash, nil] Entry hash, or nil when the report lacks deltas.
      def delta_entry(result)
        report = result.dig(:response, :report)
        return nil unless report.respond_to?(:context_total) && report.respond_to?(:baseline_total)

        mean_delta = result.dig(:response, :runs, :delta, :mean)
        { eval_name: eval_name(result), delta: mean_delta || (report.context_total - report.baseline_total).round(DeltaReport::PRECISION) }
      end

      # Lists the spread and failures of every repeated eval.
      #
      # @return [Hash] {:runs} with one entry per repeated eval, or empty when
      #   no eval was repeated.
      def repeated_runs
        entries = results.filter_map do |result|
          runs = result.dig(:response, :runs)
          next unless runs

          failures = Array(runs[:failures]).map { |failure| failure.merge(message: FormattingHelpers.valid_text(failure[:message])) }
          { eval_name: eval_name(result), **runs.except(:results), failures: failures }
        end
        entries.empty? ? {} : { runs: entries }
      end

      # The eval name as JSON accepts it: a path can hold bytes that are not valid UTF-8.
      #
      # @param result [Hash] A single-eval result envelope.
      # @return [String, nil] The name, or nil when the result has none.
      def eval_name(result)
        name = result[:eval_name]
        name && FormattingHelpers.valid_text(name)
      end
    end
  end
end
