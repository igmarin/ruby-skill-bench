# frozen_string_literal: true

require_relative 'runner_service'
require_relative 'response_cache'
require_relative 'trend_recorder_service'
require_relative '../mean_delta_report'

module SkillBench
  module Services
    # Runs one eval several times and reports the mean and the spread.
    #
    # Repeats run one after the other, so a repeated eval uses no more threads
    # than a single one. The merged result has the shape of a single
    # {RunnerService} result, plus `response[:runs]`.
    class RepeatRunnerService
      # Runs an eval the requested number of times.
      #
      # One run is handed to {RunnerService} untouched. Every other argument is
      # passed on to {RunnerService.call}.
      #
      # @param runs [Integer] How many times to run the eval
      # @return [Hash] A {RunnerService} result, with `response[:runs]` when repeated
      # @raise [ArgumentError] when runs is below 1
      def self.call(runs: 1, **)
        raise ArgumentError, 'runs must be at least 1' unless runs.positive?
        return RunnerService.call(**) if runs == 1

        new(runs: runs, **).call
      end

      # @param runs [Integer] How many times to run the eval
      # @param options [Hash] Arguments for {RunnerService.call}
      def initialize(runs:, **options)
        @runs = runs
        @options = options
        @crashes = {}
        @identity = nil
      end

      # Runs every repeat and merges the results.
      #
      # @return [Hash] The merged result envelope
      # @raise [StandardError] when every run raises, as a missing eval or skill does
      def call
        attempts = 1.upto(@runs).map { |number| attempt(number) }
        report_crashes

        completed, failed = attempts.partition { |result| result[:success] }
        summary = { requested: @runs, completed: completed.size, failures: failures(failed) }
        return failure_result(attempts, summary) if completed.empty?

        success_result(attempts, completed, summary)
      end

      private

      def attempt(number)
        runner = RunnerService.new(**@options, trend_recorder: method(:keep_identity))
        # A cached reply from an earlier repeat would hide the spread.
        result = ResponseCache.bypass { run_once(runner, number) }
        { run: number, **result, **runner.usage }
      end

      # Stands in for {TrendRecorderService} during a repeat: the trend history
      # gets one entry with the mean, under the identity of the first scored repeat.
      def keep_identity(_result, identity)
        @identity ||= identity
        RunnerService::NOT_RECORDED
      end

      def run_once(runner, number)
        runner.call
      rescue StandardError => e
        @crashes[number] = e
        { success: false, response: { error: { message: e.message } } }
      end

      # Raises when nothing but crashes happened; otherwise only logs them.
      def report_crashes
        raise @crashes.values.first if @crashes.size == @runs

        @crashes.each { |number, error| SkillBench::ErrorLogger.log_error(error, "Run #{number} failed") }
      end

      def failures(failed)
        failed.map { |result| { run: result[:run], message: result.dig(:response, :error, :message) } }
      end

      def failure_result(attempts, summary)
        message = "All #{@runs} runs failed: #{summary[:failures].map { |failure| failure[:message] }.uniq.join('; ')}"
        envelope(attempts, attempts.find { |result| result[:eval_name] }, error: { message: message }, runs: summary.merge(results: attempts))
      end

      def success_result(attempts, completed, summary)
        report = MeanDeltaReport.call(
          reports: completed.map { |result| result.dig(:response, :report) },
          run_numbers: completed.map { |result| result[:run] }
        ).dig(:response, :delta_report)
        envelope(attempts, completed.first, report: report, trend: record_trend(report, completed), runs: summary.merge(report.spread, results: attempts))
      end

      # A mean with a cut-off run stays out of the history, like a single cut-off run.
      # A failed trend write is logged by the recorder and does not discard paid runs.
      def record_trend(report, completed)
        return if completed.any? { |result| result[:cut_off].any? }

        TrendRecorderService.call({ response: { report: report } }, @identity)[:trend]
      end

      def envelope(attempts, first, **response)
        costs = attempts.filter_map { |result| result[:cost] }
        {
          success: response.key?(:report),
          **first.slice(:eval_name, :skill_name, :provider_name, :model),
          tokens: attempts.map { |result| result[:tokens] }.reduce { |total, usage| total.merge(usage) { |_key, left, right| left + right } },
          cost: costs.empty? ? nil : costs.sum.round(6),
          # A side is flagged when any judged repeat was cut off; `runs[:results]` says which.
          cut_off: %w[baseline context] & attempts.flat_map { |result| Array(result[:cut_off]) },
          response: response
        }
      end
    end
  end
end
