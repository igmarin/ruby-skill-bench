# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Services
    class JUnitFormatterTest < Minitest::Test
      def test_format_with_legacy_pass
        result = { eval_name: 'test-eval', pass: true, score: 1.0 }
        output = JUnitFormatter.format(result)

        assert_includes output, '<?xml version="1.0"?>'
        assert_includes output, '<testsuite name="SkillBench" tests="1" failures="0">'
        assert_includes output, '<testcase name="test-eval"'
        refute_includes output, '<failure'
      end

      def test_format_with_legacy_fail
        result = { eval_name: 'test-eval', pass: false, score: 0.3 }
        output = JUnitFormatter.format(result)

        assert_includes output, 'failures="1"'
        assert_includes output, '<failure message="Score: 0.3">'
      end

      def test_format_with_error_result_includes_the_error_message
        result = {
          success: false,
          eval_name: 'error-eval',
          response: { error: { message: 'Baseline agent failed: Docker daemon is not running' } }
        }
        output = JUnitFormatter.format(result)

        assert_includes output, 'failures="1"'
        assert_includes output,
                        '<failure message="Baseline agent failed: Docker daemon is not running">' \
                        'Baseline agent failed: Docker daemon is not running</failure>'
        refute_includes output, 'Score: '
      end

      def test_format_with_error_result_escapes_and_cleans_the_message
        result = {
          success: false,
          eval_name: 'error-eval',
          response: { error: { message: "Sandbox <failed> & \x00stopped" } }
        }
        output = JUnitFormatter.format(result)

        assert_includes output, 'Sandbox &lt;failed&gt; &amp; stopped'
        refute_includes output, "\x00"
      end

      def test_format_with_delta_report_pass
        report = build_delta_report(verdict: true)
        result = {
          success: true,
          response: { report: report },
          eval_name: 'delta-eval'
        }
        output = JUnitFormatter.format(result)

        assert_includes output, 'failures="0"'
        assert_includes output, '<testcase name="delta-eval"'
        refute_includes output, '<failure'
      end

      def test_format_with_delta_report_fail
        report = build_delta_report(verdict: false)
        result = {
          success: true,
          response: { report: report },
          eval_name: 'delta-eval'
        }
        output = JUnitFormatter.format(result)

        assert_includes output, 'failures="1"'
        assert_includes output, '<failure'
      end

      def test_failure_without_an_error_names_everything_that_decides_the_verdict
        result = scored_result(baseline: 80, context: 80)
        expected = '<failure message="Score: 80, threshold: 70, delta: +0, minimum delta: 10, provider: mock">Eval failed</failure>'

        assert_includes JUnitFormatter.format(result), expected
        assert_includes JUnitFormatter.format_batch({ results: [result] }), expected
      end

      def test_failure_shows_a_negative_delta
        output = JUnitFormatter.format(scored_result(baseline: 80, context: 60))

        assert_includes output, 'message="Score: 60, threshold: 70, delta: -20, minimum delta: 10, provider: mock"'
      end

      def test_failure_escapes_the_provider_name
        output = JUnitFormatter.format(scored_result(baseline: 80, context: 80, provider_name: %(a<b>&"c"\x00)))

        assert_includes output, 'provider: a&lt;b&gt;&amp;&quot;c&quot;">Eval failed</failure>'
      end

      def test_format_batch_keeps_the_error_text_of_a_failure
        result = { success: false, eval_name: 'error-eval', provider_name: 'mock', response: { error: { message: 'boom' } } }
        output = JUnitFormatter.format_batch({ results: [result] })

        assert_includes output, '<failure message="boom">boom</failure>'
      end

      def test_eval_name_holds_only_characters_that_xml_accepts
        result = { success: false, eval_name: "évals/a\x01b\xFF".b, response: { error: { message: 'no file in évals'.b } } }
        output = JUnitFormatter.format_batch({ results: [result] })

        assert_includes output, "<testcase name=\"évals/ab\uFFFD\""
        assert_includes output, '<failure message="no file in évals">'
      end

      def test_cut_off_run_is_noted_on_passing_and_failing_cases
        [true, false].each do |verdict|
          result = { success: true, eval_name: 'cut', cut_off: ['context'], response: { report: build_delta_report(verdict: verdict) } }
          output = JUnitFormatter.format(result)

          assert_includes output, '<system-out>Cut off at the step limit (max_iterations): context</system-out>'
          assert_equal !verdict, output.include?('<failure')
        end
      end

      def test_format_escapes_html_in_eval_name
        result = { eval_name: 'test<eval>&name', pass: true }
        output = JUnitFormatter.format(result)

        refute_includes output, 'test<eval>&name'
        assert_includes output, 'test&lt;eval&gt;&amp;name'
      end

      def test_format_batch_emits_one_testcase_per_result
        output = JUnitFormatter.format_batch(batch_aggregate)

        assert_equal 3, output.scan('<testcase').size
        assert_includes output, '<testsuite name="SkillBench" tests="3" failures="1">'
      end

      def test_format_batch_adds_failure_for_failing_eval
        output = JUnitFormatter.format_batch(batch_aggregate)

        assert_includes output, '<testcase name="fail-eval" classname="SkillBench">'
        assert_includes output, '<failure message="Score: 0.3">Eval failed</failure>'
      end

      def test_format_batch_escapes_eval_names
        aggregate = { results: [{ eval_name: 'a<b>&c', pass: true }], summary: {} }
        output = JUnitFormatter.format_batch(aggregate)

        refute_includes output, 'a<b>&c'
        assert_includes output, 'a&lt;b&gt;&amp;c'
      end

      def test_format_batch_handles_empty_results
        output = JUnitFormatter.format_batch({ results: [], summary: {} })

        assert_includes output, '<testsuite name="SkillBench" tests="0" failures="0">'
      end

      private

      def scored_result(baseline:, context:, provider_name: 'mock')
        report = DeltaReport.call(
          baseline: { 'correctness' => { score: baseline, max_score: 100 } },
          context: { 'correctness' => { score: context, max_score: 100 } },
          criteria: build_criteria([], nil)
        ).dig(:response, :delta_report)
        { success: true, eval_name: 'scored-eval', provider_name: provider_name, response: { report: report } }
      end

      def batch_aggregate
        results = [
          { eval_name: 'pass-legacy', pass: true, score: 1.0 },
          { eval_name: 'pass-delta', success: true, response: { report: build_delta_report(verdict: true) } },
          { eval_name: 'fail-eval', pass: false, score: 0.3 }
        ]
        { results: results, summary: { total: 3, passed: 2, failed: 1 } }
      end

      def build_delta_report(verdict:)
        dimensions = [
          Dimension.new(name: 'correctness', description: '', max_score: 30),
          Dimension.new(name: 'skill_adherence', description: '', max_score: 25)
        ]
        baseline = {
          'correctness' => { score: 12, max_score: 30 },
          'skill_adherence' => { score: 5, max_score: 25 }
        }
        context = {
          'correctness' => { score: 28, max_score: 30 },
          'skill_adherence' => { score: 22, max_score: 25 }
        }
        DeltaReport.new(
          baseline: baseline,
          context: context,
          criteria: build_criteria(dimensions, verdict)
        ).tap do |r|
          r.instance_variable_set(:@baseline_total, 17)
          r.instance_variable_set(:@context_total, 50)
          r.instance_variable_set(:@baseline_scores, { 'correctness' => 12, 'skill_adherence' => 5 })
          r.instance_variable_set(:@context_scores, { 'correctness' => 28, 'skill_adherence' => 22 })
          r.instance_variable_set(:@deltas, { 'correctness' => 16, 'skill_adherence' => 17 })
          r.instance_variable_set(:@verdict, verdict)
        end
      end

      def build_criteria(dimensions, _verdict)
        Criteria.new(path: '/dev/null').tap do |c|
          c.instance_variable_set(:@context, '')
          c.instance_variable_set(:@pass_threshold, 70)
          c.instance_variable_set(:@minimum_delta, 10)
          c.instance_variable_set(:@dimensions, dimensions)
        end
      end
    end
  end
end
