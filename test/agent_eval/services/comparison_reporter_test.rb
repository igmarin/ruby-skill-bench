# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Services
    class ComparisonReporterTest < Minitest::Test
      def setup
        @report_a = Struct.new(:dimensions, :total, :verdict).new(
          [
            Struct.new(:name, :score).new('correctness', 80.0),
            Struct.new(:name, :score).new('style', 70.0)
          ],
          75.0,
          'PASS'
        )
        @report_b = Struct.new(:dimensions, :total, :verdict).new(
          [
            Struct.new(:name, :score).new('correctness', 85.0),
            Struct.new(:name, :score).new('style', 65.0)
          ],
          75.0,
          'PASS'
        )
        @result_a = { response: { report: @report_a } }
        @result_b = { response: { report: @report_b } }
        @stdout_orig = $stdout
        $stdout = StringIO.new
      end

      def teardown
        $stdout = @stdout_orig
      end

      def test_call_prints_comparison_report
        ComparisonReporter.call(@result_a, @result_b, 'pack:rails', 'pack:hanami')

        output = $stdout.string

        assert_includes output, '=== Comparison Report ==='
        assert_includes output, 'pack:rails'
        assert_includes output, 'pack:hanami'
        assert_includes output, 'correctness'
        assert_includes output, 'style'
        assert_includes output, 'TOTAL'
        assert_includes output, 'A: PASS'
        assert_includes output, 'B: PASS'
      end

      def test_call_notes_cut_off_runs
        ComparisonReporter.call(@result_a, @result_b.merge(cut_off: ['context']), 'pack:rails', 'pack:hanami')

        assert_includes $stdout.string, 'pack:hanami: Cut off at the step limit (max_iterations): context'
        refute_includes $stdout.string, 'pack:rails: Cut off'
      end

      def test_call_prints_why_a_variant_failed
        failed = { success: false, response: { error: { message: 'no config' } } }

        ComparisonReporter.call(@result_a, failed, 'pack:rails', 'pack:hanami')

        assert_includes $stdout.string, 'pack:hanami: Error: no config'
        refute_includes $stdout.string, 'pack:rails: Error'
      end

      def test_call_prints_the_summary_not_the_judge_reply
        judged = Judge::Response.call(json: 'SECRET-REPLY is not JSON')

        ComparisonReporter.call(@result_a, judged, 'pack:rails', 'pack:hanami')

        assert_includes $stdout.string, "pack:hanami: Error: The judge's reply could not be scored."
        refute_includes $stdout.string, 'SECRET-REPLY'
      end

      def test_call_returns_early_when_reports_missing
        result_a = { response: {} }
        result_b = { response: {} }

        ComparisonReporter.call(result_a, result_b, 'A', 'B')

        output = $stdout.string

        assert_includes output, '=== Comparison Report ==='
        refute_includes output, 'correctness'
      end

      def test_call_prints_both_scores_and_a_minus_b
        dimension = Struct.new(:name, :score)
        report = Struct.new(:dimensions, :total, :verdict)
        report_a = report.new([dimension.new('correctness', 80), dimension.new('style', 7)], 75, true)
        report_b = report.new([dimension.new('correctness', 85)], 60, false)

        ComparisonReporter.call({ response: { report: report_a } }, { response: { report: report_b } }, 'A', 'B')

        output = $stdout.string

        assert_match(/correctness \| +80\.0 \| +85\.0 \| +-5\.0/, output)
        assert_match(/style +\| +7\.0 \| +0\.0 \| +\+7\.0/, output) # B has no style score
        assert_match(/TOTAL +\| +75\.0 \| +60\.0 \| +\+15\.0/, output)
        assert_includes output, '| A: PASS | B: FAIL |'
      end

      def test_call_handles_missing_total
        report_a = Struct.new(:dimensions, :total, :verdict).new(
          [Struct.new(:name, :score).new('correctness', 80.0)],
          nil,
          'PASS'
        )
        report_b = Struct.new(:dimensions, :total, :verdict).new(
          [Struct.new(:name, :score).new('correctness', 85.0)],
          nil,
          'PASS'
        )
        result_a = { response: { report: report_a } }
        result_b = { response: { report: report_b } }

        ComparisonReporter.call(result_a, result_b, 'A', 'B')

        output = $stdout.string

        refute_includes output, 'TOTAL'
      end
    end
  end
end
