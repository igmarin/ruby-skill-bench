# frozen_string_literal: true

require 'test_helper'
require 'json'

module SkillBench
  module Cli
    class BatchResultPrinterTest < Minitest::Test
      def test_human_output_is_the_default
        exit_code = nil
        out, = capture_io { exit_code = BatchResultPrinter.call(aggregate(failed: 0)) }

        assert_equal 0, exit_code
        assert_includes out, 'PASS  evals/eval-a'
        assert_includes out, 'Summary: 1 passed / 0 failed (1 total)'
      end

      def test_human_output_shows_the_scores_of_each_eval
        failing = { eval_name: 'evals/eval-c', success: true, cut_off: ['context'],
                    response: { report: report(verdict: false, baseline_total: 80, total_delta: 0) } }
        batch = aggregate(failed: 1)
        batch[:results] << failing
        out, = capture_io { BatchResultPrinter.call(batch) }

        assert_equal(
          [
            'PASS  evals/eval-a — baseline 30; context 80; delta +50',
            'FAIL  evals/eval-b — boom',
            'FAIL  evals/eval-c — baseline 80; context 80; delta +0 — Cut off at the step limit (max_iterations): context'
          ],
          out.lines(chomp: true).first(3)
        )
      end

      # A directory given on the command line under LC_ALL=C is not marked as UTF-8.
      def test_human_output_accepts_an_eval_name_that_is_not_marked_as_utf8
        batch = aggregate(failed: 0)
        batch[:results].first[:eval_name] = 'évals/e1'.b
        out, = capture_io { BatchResultPrinter.call(batch) }

        assert_equal 'PASS  évals/e1 — baseline 30; context 80; delta +50', out.lines(chomp: true).first
      end

      def test_human_output_keeps_the_spread_of_a_repeated_eval
        batch = aggregate(failed: 0)
        batch[:results].first[:response][:runs] = {
          requested: 2, completed: 2, failures: [],
          baseline: { mean: 30.0, min: 20, max: 40 }, context: { mean: 80.0, min: 75, max: 85 }, delta: { mean: 50.0, min: 45, max: 55 }
        }
        out, = capture_io { BatchResultPrinter.call(batch) }

        assert_equal 'PASS  evals/eval-a — 2 of 2 runs completed; baseline 30.0 (20 to 40); context 80.0 (75 to 85); delta +50.0 (+45 to +55)',
                     out.lines(chomp: true).first
      end

      def test_junit_format_emits_a_testsuite_and_failure_exit_code
        exit_code = nil
        out, = capture_io { exit_code = BatchResultPrinter.call(aggregate(failed: 1), format: :junit) }

        assert_equal 1, exit_code
        assert_includes out, '<testsuite name="SkillBench" tests="2" failures="1">'
        assert_includes out, '<testcase name="evals/eval-b" classname="SkillBench">'
      end

      def test_summary_emits_json_gate_and_failure_exit_code
        exit_code = nil
        out, = capture_io { exit_code = BatchResultPrinter.call(aggregate(failed: 1), summary: true) }
        parsed = JSON.parse(out)

        assert_equal 1, exit_code
        assert_equal 1, parsed['passed']
        assert_equal 1, parsed['failed']
        assert_equal 2, parsed['total']
      end

      def test_summary_takes_precedence_over_format
        out, = capture_io { BatchResultPrinter.call(aggregate(failed: 0), format: :junit, summary: true) }

        assert_includes out, '"worst_delta"'
        refute_includes out, '<testsuite'
      end

      private

      def aggregate(failed:)
        results = [{ eval_name: 'evals/eval-a', success: true, response: { report: report(verdict: true) } }]
        results << { eval_name: 'evals/eval-b', success: false, response: { error: { message: 'boom' } } } if failed.positive?
        passed = results.size - failed
        { results: results, summary: { total: results.size, passed: passed, failed: failed } }
      end

      def report(verdict:, baseline_total: 30, total_delta: 50)
        Struct.new(:verdict, :baseline_total, :context_total, :total_delta, :deltas, keyword_init: true).new(
          verdict: verdict, baseline_total: baseline_total, context_total: 80, total_delta: total_delta, deltas: {}
        )
      end
    end
  end
end
