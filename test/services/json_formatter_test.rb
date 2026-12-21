# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Services
    class JsonFormatterTest < Minitest::Test
      def test_format_returns_pretty_json
        result = { eval_name: 'test-eval', pass: true, score: 1.0 }
        output = JsonFormatter.format(result)

        parsed = JSON.parse(output)

        assert_equal 'test-eval', parsed['eval_name']
        assert parsed['pass']
        assert_in_delta(1.0, parsed['score'])
      end

      def test_format_preserves_nested_structures
        result = { response: { report: { verdict: true } } }
        output = JsonFormatter.format(result)

        parsed = JSON.parse(output)

        assert parsed['response']['report']['verdict']
      end

      def test_format_is_pretty_printed
        result = { a: 1 }
        output = JsonFormatter.format(result)

        assert_includes output, "{\n"
        assert_includes output, '  "a": 1'
        assert_includes output, '}'
      end

      def test_format_includes_tokens_and_cost
        result = {
          eval_name: 'e',
          tokens: { prompt_tokens: 100, completion_tokens: 50, total_tokens: 150 },
          cost: 0.0125
        }
        parsed = JSON.parse(JsonFormatter.format(result))

        assert_equal 150, parsed['tokens']['total_tokens']
        assert_in_delta(0.0125, parsed['cost'])
      end

      def test_format_defaults_tokens_and_cost_when_absent
        parsed = JSON.parse(JsonFormatter.format({ eval_name: 'e' }))

        assert_equal 0, parsed['tokens']['total_tokens']
        assert_nil parsed['cost']
      end

      def test_format_keeps_tokens_when_explicitly_nil
        parsed = JSON.parse(JsonFormatter.format({ eval_name: 'e', tokens: nil }))

        assert_equal 0, parsed['tokens']['total_tokens']
      end

      def test_format_writes_delta_report_scores
        parsed = JSON.parse(JsonFormatter.format(delta_report_result))
        report = parsed['response']['report']

        assert_equal %w[success eval_name response tokens cost], parsed.keys
        refute report['verdict']
        assert_equal 20, report['baseline_total']
        assert_equal 25, report['context_total']
        assert_equal 5, report['total_delta']
        assert_equal({ 'pass_threshold' => 70, 'minimum_delta' => 10 }, report['criteria'])
        assert_equal({ 'score' => 20, 'max_score' => 30, 'reasoning' => 'No tests' }, report['dimensions']['correctness']['baseline'])
        assert_equal({ 'score' => 25, 'max_score' => 30, 'reasoning' => 'Has tests' }, report['dimensions']['correctness']['context'])
      end

      private

      def delta_report_result
        report = DeltaReport.call(
          baseline: { 'correctness' => { score: 20, max_score: 30, reasoning: 'No tests' } },
          context: { 'correctness' => { score: 25, max_score: 30, reasoning: 'Has tests' } },
          criteria: Criteria.empty
        )[:response][:delta_report]
        { success: true, eval_name: 'e', response: { report: report } }
      end
    end
  end
end
