# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class MeanDeltaReportTest < Minitest::Test
    def test_passes_when_both_means_land_exactly_on_the_thresholds
      # As floats, 70.1 + 70.1 + 69.8 is just under 210.
      report = mean_report([60, 70.1], [60, 70.1], [60, 69.8], pass_threshold: 70, minimum_delta: 10)

      assert report.verdict
      assert_in_delta 70.0, report.context_total
      assert_in_delta 10.0, report.total_delta
    end

    def test_fails_on_the_mean_although_most_runs_pass
      report = mean_report([50, 75], [50, 75], [50, 30], pass_threshold: 70, minimum_delta: 10)

      refute report.verdict
    end

    def test_decides_the_verdict_before_rounding
      report = mean_report(*Array.new(299) { [50, 70] }, [50, 69], pass_threshold: 70, minimum_delta: 10)

      assert_in_delta 70.0, report.context_total
      refute report.verdict
    end

    def test_spread_reports_mean_min_and_max_of_every_total
      report = mean_report([60, 80], [50, 85], [55, 60])

      assert_equal(
        {
          baseline: { mean: 55.0, min: 50, max: 60 },
          context: { mean: 75.0, min: 60, max: 85 },
          delta: { mean: 20.0, min: 5, max: 35 }
        },
        report.spread
      )
    end

    def test_spread_hides_float_noise_of_fractional_scores
      report = mean_report([60, 69.9], [60, 70.1])

      assert_equal({ mean: 10.0, min: 9.9, max: 10.1 }, report.spread[:delta])
    end

    def test_keeps_the_reasoning_of_every_run
      report = MeanDeltaReport.call(reports: [run_report(1, 2), run_report(3, 4)], run_numbers: [1, 3])[:response][:delta_report]

      assert_equal 'Run 1: context 2 | Run 3: context 4', report.context_dimensions['correctness'][:reasoning]
    end

    def test_accepts_runs_whose_judges_scored_different_dimensions
      extra = run_report(10, 20, name: 'other')
      report = MeanDeltaReport.call(reports: [run_report(30, 40), extra])[:response][:delta_report]

      assert_in_delta 20.0, report.baseline_total
      assert_equal %w[correctness other], report.deltas.keys
      assert_in_delta 40.0, report.context_scores['correctness']
    end

    private

    def mean_report(*totals, **thresholds)
      reports = totals.map { |baseline, context| run_report(baseline, context, **thresholds) }
      MeanDeltaReport.call(reports: reports)[:response][:delta_report]
    end

    def run_report(baseline, context, name: 'correctness', pass_threshold: 70, minimum_delta: 10)
      criteria = Criteria.empty
      criteria.instance_variable_set(:@pass_threshold, pass_threshold)
      criteria.instance_variable_set(:@minimum_delta, minimum_delta)
      DeltaReport.call(
        baseline: { name => { score: baseline, max_score: 100, reasoning: "baseline #{baseline}" } },
        context: { name => { score: context, max_score: 100, reasoning: "context #{context}" } },
        criteria: criteria
      )[:response][:delta_report]
    end
  end
end
