# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class DeltaReportTest < Minitest::Test
    def test_computes_deltas_and_passes_verdict
      baseline = build_response(20, 15, 10, 8, 5)
      context = build_response(28, 22, 16, 13, 8)
      criteria = build_criteria(70, 10)

      result = DeltaReport.call(baseline: baseline, context: context, criteria: criteria)

      assert result[:success]
      report = result[:response][:delta_report]

      assert_equal 8, report.deltas['correctness']
      assert_equal 7, report.deltas['skill_adherence']
      assert_equal 6, report.deltas['code_quality']
      assert_equal 5, report.deltas['test_coverage']
      assert_equal 3, report.deltas['documentation']
      assert report.verdict
    end

    def test_fails_when_context_below_threshold
      baseline = build_response(20, 15, 10, 8, 5)
      context = build_response(10, 10, 10, 10, 10)
      criteria = build_criteria(70, 10)

      result = DeltaReport.call(baseline: baseline, context: context, criteria: criteria)

      assert result[:success]
      report = result[:response][:delta_report]

      refute report.verdict
      assert_equal 50, report.context_total
    end

    def test_fails_when_delta_below_minimum
      baseline = build_response(25, 20, 15, 12, 10)
      context = build_response(28, 22, 16, 13, 8)
      criteria = build_criteria(70, 20)

      result = DeltaReport.call(baseline: baseline, context: context, criteria: criteria)

      assert result[:success]
      report = result[:response][:delta_report]

      refute report.verdict
    end

    def test_float_noise_does_not_fail_a_gain_of_exactly_the_minimum
      baseline = build_response(7.6, 7.1, 0.6, 2.5, 5.0)
      context = build_response(8.7, 9.3, 3.9, 3.9, 7.0)

      report = DeltaReport.call(baseline: baseline, context: context, criteria: build_criteria(0, 10)).dig(:response, :delta_report)

      assert report.verdict
      assert_equal '[22.8, 32.8, 10.0]', [report.baseline_total, report.context_total, report.total_delta].to_s
      assert_equal '[1.1, 2.2, 3.3, 1.4, 2.0]', report.deltas.values.to_s
    end

    def test_negative_minimum_delta_tolerates_a_bounded_drop
      baseline = build_response(27, 22, 17, 13, 8) # 87

      { 82 => true, 77 => true, 76 => false }.each do |context_total, verdict|
        context = build_response(context_total - 60, 22, 17, 13, 8)

        assert_equal verdict, verdict_for(baseline, context, build_criteria(70, -10)), "context total #{context_total}"
      end
    end

    def test_negative_minimum_delta_still_requires_pass_threshold
      baseline = build_response(20, 18, 14, 11, 8) # 71
      context = build_response(18, 18, 14, 11, 8) # 69

      refute verdict_for(baseline, context, build_criteria(70, -10))
    end

    def test_returns_error_when_dimensions_mismatch
      baseline = build_response(20, 15, 10, 8, 5)
      context = { 'correctness' => { score: 28, max_score: 30, reasoning: '' } }
      criteria = build_criteria(70, 10)

      result = DeltaReport.call(baseline: baseline, context: context, criteria: criteria)

      refute result[:success]
      assert_match(/mismatch/, result[:response][:error][:message])
    end

    def test_preserves_baseline_reasoning
      baseline = build_response_with_reasoning(20, 'Baseline reasoning')
      context = build_response_with_reasoning(25, 'Context reasoning')
      criteria = build_criteria(70, 10)

      result = DeltaReport.call(baseline: baseline, context: context, criteria: criteria)

      assert result[:success]
      report = result[:response][:delta_report]

      assert_equal 'Baseline reasoning', report.baseline_dimensions['correctness'][:reasoning]
    end

    def test_preserves_context_reasoning
      baseline = build_response_with_reasoning(20, 'Baseline reasoning')
      context = build_response_with_reasoning(25, 'Context reasoning')
      criteria = build_criteria(70, 10)

      result = DeltaReport.call(baseline: baseline, context: context, criteria: criteria)

      assert result[:success]
      report = result[:response][:delta_report]

      assert_equal 'Context reasoning', report.context_dimensions['correctness'][:reasoning]
    end

    def test_preserves_max_score_per_dimension
      baseline = build_response_with_reasoning(20, 'Baseline reasoning')
      context = build_response_with_reasoning(25, 'Context reasoning')
      criteria = build_criteria(70, 10)

      result = DeltaReport.call(baseline: baseline, context: context, criteria: criteria)

      assert result[:success]
      report = result[:response][:delta_report]

      assert_equal 30, report.baseline_dimensions['correctness'][:max_score]
      assert_equal 30, report.context_dimensions['correctness'][:max_score]
    end

    def test_to_h_exposes_scores_verdict_thresholds_and_reasoning
      report = DeltaReport.call(
        baseline: build_response_with_reasoning(20, 'Baseline reasoning'),
        context: build_response_with_reasoning(25, 'Context reasoning'),
        criteria: build_criteria(20, 5)
      )[:response][:delta_report]

      expected = {
        verdict: true,
        baseline_total: 20,
        context_total: 25,
        total_delta: 5,
        criteria: { pass_threshold: 20, minimum_delta: 5 },
        deltas: { 'correctness' => 5 },
        baseline_scores: { 'correctness' => 20 },
        context_scores: { 'correctness' => 25 },
        dimensions: {
          'correctness' => {
            baseline: { score: 20, max_score: 30, reasoning: 'Baseline reasoning' },
            context: { score: 25, max_score: 30, reasoning: 'Context reasoning' }
          }
        }
      }

      assert_equal expected, report.to_h
    end

    private

    def verdict_for(baseline, context, criteria)
      DeltaReport.call(baseline: baseline, context: context, criteria: criteria).dig(:response, :delta_report).verdict
    end

    def build_response_with_reasoning(score, reasoning)
      {
        'correctness' => { score: score, max_score: 30, reasoning: reasoning }
      }
    end

    def build_response(correctness, skill, quality, coverage, docs)
      {
        'correctness' => { score: correctness, max_score: 30, reasoning: '' },
        'skill_adherence' => { score: skill, max_score: 25, reasoning: '' },
        'code_quality' => { score: quality, max_score: 20, reasoning: '' },
        'test_coverage' => { score: coverage, max_score: 15, reasoning: '' },
        'documentation' => { score: docs, max_score: 10, reasoning: '' }
      }
    end

    def build_criteria(threshold, delta)
      dimensions = [
        Dimension.new(name: 'correctness', description: '', max_score: 30),
        Dimension.new(name: 'skill_adherence', description: '', max_score: 25),
        Dimension.new(name: 'code_quality', description: '', max_score: 20),
        Dimension.new(name: 'test_coverage', description: '', max_score: 15),
        Dimension.new(name: 'documentation', description: '', max_score: 10)
      ]
      Criteria.new(path: '/dev/null').tap do |c|
        c.instance_variable_set(:@context, '')
        c.instance_variable_set(:@pass_threshold, threshold)
        c.instance_variable_set(:@minimum_delta, delta)
        c.instance_variable_set(:@dimensions, dimensions)
      end
    end
  end
end
