# frozen_string_literal: true

require 'test_helper'
require 'json'

module SkillBench
  module Cli
    class RunCommandTest < Minitest::Test
      def setup
        @tmp_dir = Dir.mktmpdir('cli_run_test')
        @original_dir = Dir.pwd
        Dir.chdir(@tmp_dir)
        # Keep the developer's ~/skill-bench.json out of the config these tests load.
        Dir.stubs(:home).returns(File.join(@tmp_dir, 'home'))

        FileUtils.mkdir_p('evals/test-eval')
        File.write('evals/test-eval/task.md', 'Test task')
        File.write('evals/test-eval/criteria.json', valid_criteria_json)

        FileUtils.mkdir_p('skills/test-skill')
        File.write('skills/test-skill/SKILL.md', 'Test skill')

        config = {
          provider: 'mock',
          max_execution_time: 30,
          config: {}
        }
        File.write('skill-bench.json', JSON.generate(config))

        SkillBench::Evaluation::Runner.stubs(:call).returns({
                                                              success: true,
                                                              response: { report: build_report_struct }
                                                            })
      end

      def teardown
        Dir.chdir(@original_dir)
        FileUtils.rm_rf(@tmp_dir)
      end

      def test_pack_without_skill_returns_error
        Commands::Run.expects(:run).never

        exit_code = nil
        _, err = capture_io { exit_code = RunCommand.call(['test-eval', '--pack=rails']) }

        assert_equal 1, exit_code
        assert_includes err, 'Error: skill name is required, also with --pack'
      end

      def test_batch_pack_without_skill_returns_error
        SkillBench::Services::BatchRunnerService.expects(:call).never

        exit_code = nil
        _, err = capture_io { exit_code = RunCommand.call(['--all', '--pack=rails']) }

        assert_equal 1, exit_code
        assert_includes err, 'Error: skill name is required, also with --pack'
      end

      def test_call_with_eval_and_skill
        exit_code = RunCommand.call(['test-eval', '--skill=test-skill'])

        assert_equal 0, exit_code
      end

      def test_call_with_full_path_eval
        exit_code = RunCommand.call(['evals/test-eval', '--skill=test-skill'])

        assert_equal 0, exit_code
      end

      def test_call_without_eval_returns_error
        exit_code = RunCommand.call(['--skill=test-skill'])

        assert_equal 1, exit_code
      end

      def test_call_without_skill_returns_error
        exit_code = RunCommand.call(['test-eval'])

        assert_equal 1, exit_code
      end

      def test_call_with_multiple_skills
        FileUtils.mkdir_p('skills/second-skill')
        File.write('skills/second-skill/SKILL.md', 'Second skill')

        SkillBench::Evaluation::Runner.expects(:call).with do |args|
          args[:skill_context].include?('Test skill') && args[:skill_context].include?('Second skill')
        end.returns({
                      success: true,
                      response: { report: build_report_struct }
                    })

        exit_code = RunCommand.call(['test-eval', '--skill=test-skill', '--skill=second-skill'])

        assert_equal 0, exit_code
      end

      def test_all_flag_dispatches_to_batch_runner
        SkillBench::Services::BatchRunnerService.expects(:call).returns(batch_aggregate(failed: 0))

        exit_code = RunCommand.call(['--all', '--skill=test-skill'])

        assert_equal 0, exit_code
      end

      def test_evals_dir_flag_dispatches_to_batch_runner_with_dir
        SkillBench::Services::BatchRunnerService.expects(:call).with do |kw|
          kw[:evals_dir] == 'custom-evals'
        end.returns(batch_aggregate(failed: 0))

        exit_code = RunCommand.call(['--evals-dir=custom-evals', '--skill=test-skill'])

        assert_equal 0, exit_code
      end

      def test_batch_exit_code_nonzero_when_any_eval_fails
        SkillBench::Services::BatchRunnerService.stubs(:call).returns(batch_aggregate(failed: 1))

        exit_code = RunCommand.call(['--all', '--skill=test-skill'])

        assert_equal 1, exit_code
      end

      def test_all_flag_with_junit_format_emits_xml
        SkillBench::Services::BatchRunnerService.stubs(:call).returns(batch_aggregate(failed: 0))

        exit_code = nil
        out, = capture_io { exit_code = RunCommand.call(['--all', '--skill=test-skill', '--format=junit']) }

        assert_equal 0, exit_code
        assert_includes out, '<testsuite name="SkillBench"'
        assert_includes out, '<testcase name="evals/eval-a"'
      end

      def test_all_flag_with_summary_emits_json_gate
        SkillBench::Services::BatchRunnerService.stubs(:call).returns(batch_aggregate(failed: 1))

        exit_code = nil
        out, = capture_io { exit_code = RunCommand.call(['--all', '--skill=test-skill', '--summary']) }
        parsed = JSON.parse(out)

        assert_equal 1, exit_code
        assert_equal 1, parsed['failed']
        assert_equal 2, parsed['total']
      end

      def test_batch_with_an_invalid_eval_reports_it_in_every_format
        FileUtils.mkdir_p('evals/broken')
        File.write('evals/broken/task.md', 'Task')
        File.write('evals/broken/follow_ups.json', '{')

        human, junit, json = %w[human junit json].map do |format|
          capture_io { assert_equal 1, RunCommand.call(['--all', '--skill=test-skill', "--format=#{format}"]) }.first
        end

        assert_match(%r{^FAIL  evals/broken — Failed to load follow_ups.json}, human)
        assert_includes human, 'PASS  evals/test-eval'
        assert_includes junit, 'tests="2" failures="1"'
        assert_includes junit, '<testcase name="evals/broken"'
        summary = JSON.parse(json)

        assert_equal [1, 1], summary.values_at('passed', 'failed')
        assert_equal 'evals/broken', summary['errors'].first['eval_name']
        assert_match(/Failed to load follow_ups.json/, summary['errors'].first['message'])
      end

      def test_batch_without_skill_returns_error
        SkillBench::Services::BatchRunnerService.expects(:call).never

        exit_code = RunCommand.call(['--all'])

        assert_equal 1, exit_code
      end

      def test_pack_and_manifest_flags_reach_the_runner
        failed = { success: false, response: { error: { message: 'stop' } } }
        Commands::Run.expects(:run).with { |kwargs| kwargs[:pack] == 'rails' && kwargs[:registry_manifest] == 'reg.json' }.returns(failed)

        capture_io { RunCommand.call(['test-eval', '--skill=test-skill', '--pack=rails', '--registry-manifest=reg.json']) }
      end

      def test_pack_and_manifest_flags_reach_a_batch_run
        Services::BatchRunnerService.expects(:call)
                                    .with { |kwargs| kwargs[:pack] == 'rails' && kwargs[:registry_manifest] == 'reg.json' }
                                    .returns(batch_aggregate(failed: 0))

        capture_io { RunCommand.call(['--all', '--skill=test-skill', '--pack=rails', '--registry-manifest=reg.json']) }
      end

      def test_cache_flag_turns_the_response_cache_on
        original = ENV.fetch('SKILL_BENCH_CACHE', nil)
        ENV.delete('SKILL_BENCH_CACHE')

        capture_io { RunCommand.call(['test-eval', '--skill=test-skill', '--cache']) }

        assert_predicate Services::ResponseCache, :enabled?
      ensure
        ENV['SKILL_BENCH_CACHE'] = original
        Services::ResponseCache.clear
      end

      def test_unknown_keys_warn_without_changing_run_stdout_or_exit_code
        args = -> { ['run', 'test-eval', '--skill=test-skill', '--format=json'] }
        expected_stdout, = capture_io { assert_equal 0, CLI.call(args.call) }
        FileUtils.rm_f(TrendTracker::DEFAULT_HISTORY_FILE)

        File.write('skill-bench.json', { provider: 'mock', max_execution_time: 30, max_exection_time: 5, config: { modle: 'sk-test-unused' } }.to_json)
        stdout, stderr = capture_io { assert_equal 0, CLI.call(args.call) }

        assert_equal expected_stdout, stdout
        assert_equal 2, stderr.lines.size
        assert_match(/skill-bench\.json.*max_exection_time.*max_execution_time/, stderr)
        assert_match(/skill-bench\.json.*config\.modle.*config\.model/, stderr)
        refute_includes stderr, 'sk-test-unused'
      end

      private

      def batch_aggregate(failed:)
        results = [{ success: true, eval_name: 'evals/eval-a', response: { report: build_report_struct } }]
        results << { success: false, eval_name: 'evals/eval-b', response: { error: { message: 'boom' } } } if failed.positive?
        passed = results.size - failed
        { results: results, summary: { total: results.size, passed: passed, failed: failed } }
      end

      def build_report_struct
        Struct.new(:verdict, :baseline_total, :context_total, :total_delta, :deltas, keyword_init: true).new(
          verdict: true, baseline_total: 30, context_total: 80, total_delta: 50, deltas: { 'correctness' => 16 }
        )
      end

      def valid_criteria_json
        {
          context: 'Evaluate test',
          dimensions: [
            { name: 'correctness', max_score: 30 },
            { name: 'skill_adherence', max_score: 25 },
            { name: 'code_quality', max_score: 20 },
            { name: 'test_coverage', max_score: 15 },
            { name: 'documentation', max_score: 10 }
          ],
          pass_threshold: 70,
          minimum_delta: 10
        }.to_json
      end
    end
  end
end
