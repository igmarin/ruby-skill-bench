# frozen_string_literal: true

require 'test_helper'
require 'json'

module SkillBench
  module Services
    class SummaryFormatterTest < Minitest::Test
      def test_reports_counts_from_summary
        parsed = JSON.parse(SummaryFormatter.format(sample_aggregate))

        assert_equal 2, parsed['passed']
        assert_equal 1, parsed['failed']
        assert_equal 3, parsed['total']
      end

      def test_sums_total_tokens_across_results
        parsed = JSON.parse(SummaryFormatter.format(sample_aggregate))

        assert_equal 450, parsed['tokens']
      end

      def test_sums_non_nil_costs
        parsed = JSON.parse(SummaryFormatter.format(sample_aggregate))

        assert_in_delta(0.06, parsed['cost'])
      end

      def test_cost_and_worst_delta_have_no_float_noise
        results = [0.1, 0.2].map { |cost| result('evals/noisy', cost: cost, tokens: 1, report: report(22.8, 32.699999999999996)) }
        parsed = JSON.parse(SummaryFormatter.format(envelope(results, passed: 2, failed: 0)))

        assert_equal '0.3', parsed['cost'].to_s
        assert_equal '9.9', parsed['worst_delta']['delta'].to_s
      end

      def test_worst_delta_picks_smallest_skill_vs_baseline_delta
        parsed = JSON.parse(SummaryFormatter.format(sample_aggregate))

        assert_equal 'evals/eval-c', parsed['worst_delta']['eval_name']
        assert_equal 5, parsed['worst_delta']['delta']
      end

      def test_cost_is_null_when_no_result_reports_a_cost
        results = [result('evals/only', cost: nil, tokens: 10, report: report(40, 80))]
        parsed = JSON.parse(SummaryFormatter.format(envelope(results, passed: 1, failed: 0)))

        assert_nil parsed['cost']
      end

      def test_tolerates_results_without_a_delta_report
        results = [result('evals/no-report', cost: 0.01, tokens: 100, report: nil)]
        parsed = JSON.parse(SummaryFormatter.format(envelope(results, passed: 1, failed: 0)))

        assert_nil parsed['worst_delta']
        assert_equal 100, parsed['tokens']
      end

      def test_treats_missing_tokens_as_zero
        results = [{ eval_name: 'evals/bare', cost: 0.01, response: { report: report(40, 80) } }]
        parsed = JSON.parse(SummaryFormatter.format(envelope(results, passed: 1, failed: 0)))

        assert_equal 0, parsed['tokens']
      end

      def test_lists_evals_with_a_cut_off_run
        aggregate = sample_aggregate

        assert_equal [], JSON.parse(SummaryFormatter.format(aggregate))['cut_off']

        aggregate[:results][1][:cut_off] = ['baseline']

        assert_equal ['evals/eval-b'], JSON.parse(SummaryFormatter.format(aggregate))['cut_off']
      end

      def test_lists_errors_only_when_an_eval_failed_with_one
        aggregate = sample_aggregate

        refute_includes JSON.parse(SummaryFormatter.format(aggregate)), 'errors'

        aggregate[:results] << { success: false, eval_name: 'evals/bad', response: { error: { message: 'boom' } } }

        assert_equal [{ 'eval_name' => 'evals/bad', 'message' => 'boom' }],
                     JSON.parse(SummaryFormatter.format(aggregate))['errors']
      end

      # JSON parse errors quote the bytes of the invalid file; provider messages can be binary strings.
      def test_error_messages_with_invalid_bytes_do_not_break_the_json
        ["bad \xFF".dup, "bad \xFF".b].each do |message|
          results = [
            { success: false, eval_name: 'evals/bad', response: { error: { message: message } } },
            { success: true, eval_name: 'evals/repeated', response: { runs: { requested: 2, failures: [{ run: 1, message: message }] } } }
          ]

          summary = JSON.parse(SummaryFormatter.format(results: results, summary: { total: 2, passed: 1, failed: 1 }))

          assert_equal "bad \uFFFD", summary['errors'].first['message']
          assert_equal [{ 'run' => 1, 'message' => "bad \uFFFD" }], summary['runs'].first['failures']
        end
      end

      def test_keys_other_than_evals_keep_their_name_type_and_value
        parsed = JSON.parse(SummaryFormatter.format(envelope(mixed_results, passed: 2, failed: 2)))

        assert_equal(
          {
            'passed' => 2,
            'failed' => 2,
            'total' => 4,
            'tokens' => 600,
            'cost' => 0.06,
            'worst_delta' => { 'eval_name' => 'evals/cut', 'delta' => 5 },
            'cut_off' => ['evals/cut'],
            'errors' => [{ 'eval_name' => 'evals/bad', 'message' => 'boom' }],
            'runs' => [{
              'eval_name' => 'evals/repeated', 'requested' => 2, 'completed' => 2,
              'baseline' => { 'mean' => 45.0, 'min' => 40, 'max' => 50 },
              'context' => { 'mean' => 82.5, 'min' => 80, 'max' => 85 },
              'delta' => { 'mean' => 37.5, 'min' => 35, 'max' => 40 },
              'failures' => []
            }],
            'model' => 'mock',
            'gem_version' => VERSION,
            'schema_version' => JsonFormatter::SCHEMA_VERSION
          },
          parsed.except('evals')
        )
      end

      def test_evals_lists_the_verdict_and_scores_of_each_eval
        results = [
          scored('evals/good', delta_report(baseline: 30, context: 80)),
          scored('evals/flat', delta_report(baseline: 80, context: 80))
        ]

        assert_equal(
          [
            { 'eval_name' => 'evals/good', 'verdict' => 'PASS', 'baseline_total' => 30, 'context_total' => 80, 'delta' => 50 },
            { 'eval_name' => 'evals/flat', 'verdict' => 'FAIL', 'baseline_total' => 80, 'context_total' => 80, 'delta' => 0 }
          ],
          evals_of(results)
        )
      end

      def test_evals_reports_the_means_of_a_repeated_eval
        assert_equal(
          [{ 'eval_name' => 'evals/repeated', 'verdict' => 'PASS', 'baseline_total' => 45.0, 'context_total' => 82.5, 'delta' => 37.5 }],
          evals_of([repeated('evals/repeated')])
        )
      end

      def test_evals_lists_an_eval_that_failed_with_an_error_without_scores
        aggregate = envelope(mixed_results, passed: 2, failed: 2)
        parsed = JSON.parse(SummaryFormatter.format(aggregate))

        assert_equal(
          { 'eval_name' => 'evals/bad', 'verdict' => 'FAIL', 'baseline_total' => nil, 'context_total' => nil, 'delta' => nil },
          parsed['evals'].find { |entry| entry['eval_name'] == 'evals/bad' }
        )
        assert_equal [{ 'eval_name' => 'evals/bad', 'message' => 'boom' }], parsed['errors']
        assert_equal(%w[PASS FAIL FAIL PASS], parsed['evals'].map { |entry| entry['verdict'] })
      end

      def test_evals_has_no_scores_when_every_repeat_failed
        failures = [{ run: 1, message: 'boom' }, { run: 2, message: 'boom' }]
        response = { error: { message: 'All 2 runs failed: boom' }, runs: { requested: 2, completed: 0, failures: failures } }

        assert_equal(
          [{ 'eval_name' => 'evals/bad', 'verdict' => 'FAIL', 'baseline_total' => nil, 'context_total' => nil, 'delta' => nil }],
          evals_of([{ success: false, eval_name: 'evals/bad', response: response }])
        )
      end

      def test_evals_replaces_invalid_bytes_in_an_eval_name
        results = [
          scored('evals/good', delta_report(baseline: 80, context: 80)),
          scored("evals/bad\xFF", delta_report(baseline: 30, context: 80))
        ]

        assert_equal(['evals/good', "evals/bad\uFFFD"], evals_of(results).map { |entry| entry['eval_name'] })
      end

      def test_every_list_replaces_invalid_bytes_in_an_eval_name
        results = [
          scored("evals/cut\xFF", delta_report(baseline: 80, context: 80), cut_off: ['context']),
          { success: false, eval_name: "evals/bad\xFF", response: { error: { message: 'boom' } } },
          repeated("evals/rep\xFF")
        ]
        parsed = JSON.parse(SummaryFormatter.format(envelope(results, passed: 1, failed: 2)))

        assert_equal "evals/cut\uFFFD", parsed['worst_delta']['eval_name']
        assert_equal ["evals/cut\uFFFD"], parsed['cut_off']
        assert_equal(["evals/bad\uFFFD"], parsed['errors'].map { |entry| entry['eval_name'] })
        assert_equal(["evals/rep\uFFFD"], parsed['runs'].map { |entry| entry['eval_name'] })
      end

      def test_output_is_pretty_printed
        output = SummaryFormatter.format(sample_aggregate)

        assert_includes output, "{\n"
        assert_includes output, '  "passed":'
      end

      def test_adds_the_model_and_the_versions
        aggregate = sample_aggregate
        # The first eval raised, so its result has no model.
        aggregate[:results][1][:model] = 'gpt-6-luna'
        parsed = JSON.parse(SummaryFormatter.format(aggregate))

        assert_equal ['gpt-6-luna', VERSION, JsonFormatter::SCHEMA_VERSION], parsed.values_at('model', 'gem_version', 'schema_version')
      end

      def test_model_is_null_when_no_result_has_one
        parsed = JSON.parse(SummaryFormatter.format(sample_aggregate))

        assert parsed.key?('model')
        assert_nil parsed['model']
      end

      def test_every_key_of_2_2_2_keeps_its_name_and_type
        aggregate = sample_aggregate
        aggregate[:results][0][:response][:runs] = { requested: 2, completed: 2, failures: [] }
        aggregate[:results] << { success: false, eval_name: 'evals/bad', response: { error: { message: 'boom' } } }
        parsed = JSON.parse(SummaryFormatter.format(aggregate))
        types = {
          'passed' => Integer, 'failed' => Integer, 'total' => Integer, 'tokens' => Integer, 'cost' => Float,
          'worst_delta' => Hash, 'cut_off' => Array, 'errors' => Array, 'runs' => Array
        }

        assert_equal types, parsed.slice(*types.keys).transform_values(&:class)
        assert_equal %w[evals gem_version model schema_version], (parsed.keys - types.keys).sort
      end

      private

      def evals_of(results)
        JSON.parse(SummaryFormatter.format(envelope(results, passed: 0, failed: 0)))['evals']
      end

      # A passing, a cut-off, an errored and a repeated eval, which fill every key.
      def mixed_results
        [
          scored('evals/good', delta_report(baseline: 30, context: 80), cost: 0.02, tokens: 100).merge(model: 'mock'),
          scored('evals/cut', delta_report(baseline: 35, context: 40), cost: 0.04, tokens: 200, cut_off: ['context']),
          { success: false, eval_name: 'evals/bad', response: { error: { message: 'boom' } } },
          repeated('evals/repeated')
        ]
      end

      def scored(name, report, cost: nil, tokens: 0, cut_off: [])
        result(name, cost: cost, tokens: tokens, report: report).merge(success: true, cut_off: cut_off)
      end

      def repeated(name)
        reports = [delta_report(baseline: 40, context: 80), delta_report(baseline: 50, context: 85)]
        mean = MeanDeltaReport.call(reports: reports).dig(:response, :delta_report)
        scored(name, mean, tokens: 300).tap do |result|
          result[:response][:runs] = { requested: 2, completed: 2, failures: [], **mean.spread, results: reports }
        end
      end

      def delta_report(baseline:, context:)
        DeltaReport.call(
          baseline: { 'correctness' => { score: baseline, max_score: 100 } },
          context: { 'correctness' => { score: context, max_score: 100 } },
          criteria: Struct.new(:pass_threshold, :minimum_delta).new(70, 10)
        ).dig(:response, :delta_report)
      end

      def sample_aggregate
        results = [
          result('evals/eval-a', cost: 0.02, tokens: 100, report: report(30, 80)), # delta 50
          result('evals/eval-b', cost: 0.04, tokens: 200, report: report(20, 60)), # delta 40
          result('evals/eval-c', cost: nil, tokens: 150, report: report(35, 40))   # delta 5 (worst)
        ]
        envelope(results, passed: 2, failed: 1)
      end

      def envelope(results, passed:, failed:)
        { results: results, summary: { total: results.size, passed: passed, failed: failed } }
      end

      def result(name, tokens:, cost:, report:)
        {
          eval_name: name,
          tokens: { total_tokens: tokens },
          cost: cost,
          response: { report: report }
        }
      end

      def report(baseline_total, context_total)
        Struct.new(:baseline_total, :context_total, keyword_init: true).new(
          baseline_total: baseline_total, context_total: context_total
        )
      end
    end
  end
end
