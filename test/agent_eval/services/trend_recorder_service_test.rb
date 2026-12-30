# frozen_string_literal: true

require 'test_helper'
require 'json'

module SkillBench
  module Services
    class TrendRecorderServiceTest < Minitest::Test
      def setup
        @tmp_dir = Dir.mktmpdir('trend_recorder_test')
        @history_file = File.join(@tmp_dir, 'trends.json')
        @identity = {
          eval_name: 'evals/test-eval', skill_names: ['skills/test-skill'], provider: 'mock', model: 'mock', gem_version: VERSION,
          schema_version: TrendTracker::SCHEMA_VERSION, skill_fingerprint: 'skill-1', eval_fingerprint: 'eval-1'
        }
        @result = {
          success: true,
          response: {
            report: Struct.new(:verdict, :baseline_total, :context_total, :deltas, keyword_init: true).new(
              verdict: true,
              baseline_total: 30,
              context_total: 80,
              deltas: { 'correctness' => 16 }
            )
          }
        }
      end

      def teardown
        FileUtils.rm_rf(@tmp_dir)
      end

      def test_call_records_and_computes_trend
        TrendTracker.any_instance.stubs(:trend_for).returns({ delta: 5 })
        TrendTracker.any_instance.stubs(:record).returns({ success: true })

        result = TrendRecorderService.call(@result, @identity)

        assert result[:success]
        assert_equal({ delta: 5 }, result[:trend])
      end

      def test_call_returns_error_when_record_fails
        TrendTracker.any_instance.stubs(:trend_for).returns({})
        TrendTracker.any_instance.stubs(:record).returns({ success: false, error: { message: 'Record failed' } })

        result = TrendRecorderService.call(@result, @identity)

        refute result[:success]
        assert_includes result[:response][:error][:message], 'Trend tracking record failed'
      end

      def test_call_handles_unexpected_record_response
        TrendTracker.any_instance.stubs(:trend_for).returns({})
        TrendTracker.any_instance.stubs(:record).returns('unexpected')

        result = TrendRecorderService.call(@result, @identity)

        refute result[:success]
        assert_includes result[:response][:error][:message], 'Unexpected record response'
      end

      def test_call_handles_standard_error
        TrendTracker.any_instance.stubs(:trend_for).raises(StandardError, 'Trend error')

        result = TrendRecorderService.call(@result, @identity)

        refute result[:success]
        assert_includes result[:response][:error][:message], 'Trend error'
      end

      def test_call_extracts_error_message_from_hash
        TrendTracker.any_instance.stubs(:trend_for).returns({})
        TrendTracker.any_instance.stubs(:record).returns(
          success: false,
          response: { error: { message: 'Specific error' } }
        )

        result = TrendRecorderService.call(@result, @identity)

        refute result[:success]
        assert_includes result[:response][:error][:message], 'Specific error'
      end

      # End-to-end against a real history file: the run must load history only
      # once (no duplicate parse), compute the trend against the previous run,
      # and append the new entry.
      def test_call_loads_history_once_and_records_with_trend
        tracker = TrendTracker.new(history_file: @history_file)
        TrendTracker.stubs(:new).returns(tracker)
        tracker.record(report_result(context_total: 80).merge(identity: @identity))

        persistence = tracker.instance_variable_get(:@persistence)
        load_calls = 0
        original_load = persistence.method(:load)
        persistence.define_singleton_method(:load) do
          load_calls += 1
          original_load.call
        end

        result = TrendRecorderService.call(report_result(context_total: 95), @identity)

        assert result[:success]
        assert_equal :improved, result[:trend][:context_trend]
        assert_equal 15, result[:trend][:context_delta]
        assert_equal 1, load_calls, 'history should be loaded exactly once per run'

        history = JSON.parse(File.read(@history_file), symbolize_names: true)

        assert_equal 2, history.size
      end

      # Concurrent records (as in a batch run) must serialize their
      # read-modify-write of the shared trend file: every call succeeds and no
      # appended entry is lost to a temp-file rename race.
      def test_concurrent_records_do_not_lose_entries
        original_dir = Dir.pwd
        Dir.chdir(@tmp_dir)

        threads = Array.new(8) do |i|
          Thread.new { TrendRecorderService.call(report_result, @identity.merge(eval_name: "evals/eval-#{i}")) }
        end
        results = threads.map(&:value)

        assert(results.all? { |result| result[:success] })

        history = JSON.parse(File.read(TrendTracker::DEFAULT_HISTORY_FILE), symbolize_names: true)

        assert_equal 8, history.size
      ensure
        Dir.chdir(original_dir)
      end

      def test_every_spelling_of_an_eval_and_a_skill_shares_one_history
        in_mock_project do
          run_cli('e1', '--skill', 's1')
          run_cli('evals/e1', '--skill', 'skills/s1')
          run_cli('--all', '--skill', 'skills/s1')
          entries = JSON.parse(File.read(TrendTracker::DEFAULT_HISTORY_FILE))

          assert_equal 3, entries.size
          assert_equal([['evals/e1', ['skills/s1']]], entries.map { |entry| entry.values_at('eval_name', 'skill_names') }.uniq)

          json = JSON.parse(run_cli('e1', '--skill', 'skills/s1', '--format', 'json'))

          assert_equal 4, json.dig('response', 'trend', 'judge_variance', 'n')
          assert_equal %w[e1 skills/s1], json.values_at('eval_name', 'skill_name')
        end
      end

      def test_the_first_run_with_another_provider_prints_no_trend
        in_mock_project do
          run_cli('e1', '--skill', 's1')

          assert_includes run_cli('e1', '--skill', 's1'), 'TREND:'

          write_config(provider: 'openai', config: { api_key: 'fake-key', model: 'gpt-4o' })
          stub_scored_run
          first = run_cli('e1', '--skill', 's1')

          assert_includes first, 'VERDICT:'
          refute_includes first, 'TREND'
          assert_includes run_cli('e1', '--skill', 's1'), 'TREND:'
        end
      end

      def test_the_first_run_after_the_task_or_the_criteria_change_prints_no_trend
        in_mock_project do
          run_cli('e1', '--skill', 's1')

          assert_includes run_cli('e1', '--skill', 's1'), 'TREND:'

          %w[task.md criteria.json].each do |file|
            File.write("evals/e1/#{file}", "#{File.read("evals/e1/#{file}")}\n")
            changed = run_cli('e1', '--skill', 's1')

            assert_includes changed, 'VERDICT:'
            refute_includes changed, 'TREND', file
          end
        end
      end

      private

      # Runs the block in a mock-provider project with one eval and one skill.
      def in_mock_project
        Dir.chdir(@tmp_dir) do
          FileUtils.mkdir_p(%w[evals skills/s1])
          write_config(provider: 'mock', config: {})
          capture_io { Commands::EvalNew.run(name: 'e1') }
          File.write('skills/s1/SKILL.md', 'Skill')
          yield
        end
      ensure
        Models::Config.instance_variable_set(:@loaded, nil)
        Config.reset
      end

      def write_config(**config)
        File.write('skill-bench.json', JSON.generate(config))
        Models::Config.instance_variable_set(:@loaded, nil)
      end

      def run_cli(*args)
        out, err = capture_io { Cli::RunCommand.call(args) }

        refute_includes err, 'Error'
        out
      end

      # Stands in for the agents and the judge of a paid provider.
      def stub_scored_run
        scores = { 'correctness' => { score: 20, max_score: 30, reasoning: 'Fine' } }
        report = DeltaReport.call(baseline: scores, context: scores, criteria: Criteria.empty)[:response][:delta_report]
        AgentSpawnerService.stubs(:call).returns({ result: 'Done', status: :success, usage: {}, iterations: [] })
        Evaluation::Runner.stubs(:call).returns({ success: true, response: { report: report } })
      end

      def report_result(baseline_total: 30, context_total: 80)
        {
          success: true,
          response: {
            report: Struct.new(:verdict, :baseline_total, :context_total, :deltas, keyword_init: true).new(
              verdict: true,
              baseline_total: baseline_total,
              context_total: context_total,
              deltas: { 'correctness' => 16 }
            )
          }
        }
      end
    end
  end
end
