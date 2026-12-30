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

        assert_equal %w[success eval_name response tokens cost model gem_version schema_version], parsed.keys
        refute report['verdict']
        assert_equal 20, report['baseline_total']
        assert_equal 25, report['context_total']
        assert_equal 5, report['total_delta']
        assert_equal({ 'pass_threshold' => 70, 'minimum_delta' => 10 }, report['criteria'])
        assert_equal({ 'score' => 20, 'max_score' => 30, 'reasoning' => 'No tests' }, report['dimensions']['correctness']['baseline'])
        assert_equal({ 'score' => 25, 'max_score' => 30, 'reasoning' => 'Has tests' }, report['dimensions']['correctness']['context'])
      end

      def test_format_adds_the_model_and_the_versions
        parsed = JSON.parse(JsonFormatter.format({ eval_name: 'e', model: 'gpt-6-luna' }))

        assert_equal ['gpt-6-luna', VERSION, JsonFormatter::SCHEMA_VERSION], parsed.values_at('model', 'gem_version', 'schema_version')
        assert_kind_of Integer, parsed['schema_version']
      end

      def test_format_writes_a_null_model_when_there_is_none
        parsed = JSON.parse(JsonFormatter.format({ eval_name: 'e' }))

        assert parsed.key?('model')
        assert_nil parsed['model']
      end

      def test_every_key_of_2_2_2_keeps_its_name_and_type
        result = delta_report_result
        result[:response].merge!(trend: nil, baseline_iterations: [], context_iterations: [])
        result.merge!(skill_name: 's', provider_name: 'openai', cut_off: [], cost: 0.01, model: 'gpt-6-luna',
                      tokens: { prompt_tokens: 1, completion_tokens: 2, total_tokens: 3 })
        parsed = JSON.parse(JsonFormatter.format(result))
        types = {
          'success' => TrueClass, 'eval_name' => String, 'skill_name' => String, 'provider_name' => String,
          'tokens' => Hash, 'cost' => Float, 'cut_off' => Array, 'response' => Hash
        }

        assert_equal types, parsed.slice(*types.keys).transform_values(&:class)
        assert_equal %w[gem_version model schema_version], (parsed.keys - types.keys).sort
        assert_equal %w[report trend baseline_iterations context_iterations], parsed['response'].keys
        assert_equal({ 'prompt_tokens' => 1, 'completion_tokens' => 2, 'total_tokens' => 3 }, parsed['tokens'])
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
