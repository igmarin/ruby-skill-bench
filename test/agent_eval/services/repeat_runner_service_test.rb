# frozen_string_literal: true

require 'test_helper'
require 'json'

module SkillBench
  module Services
    # Runs the real agent and judge pipeline against a scripted provider, with the response cache on.
    class RepeatRunnerServiceTest < Minitest::Test
      # Provider double: agents and judges each read the script entry of their run,
      # [baseline score, context score] plus the names of any sides that never finish.
      class ScriptedClient
        class << self
          attr_accessor :agent_calls, :judge_calls, :judge_prompts, :user_messages, :script

          def reset(script)
            self.script = script
            self.agent_calls = Hash.new(0)
            self.judge_calls = Hash.new(0)
            self.judge_prompts = Queue.new
            self.user_messages = { baseline: [], context: [] }
          end

          def call(system_prompt:, messages:, tools: nil, **_options)
            return judge(messages.first[:content]) unless tools

            agent(system_prompt.include?('Test skill') ? :context : :baseline, messages)
          end

          private

          def agent(side, messages)
            agent_calls[side] += 1 if messages.size == 1
            user_messages[side] << messages.last[:content] if messages.last[:role] == 'user'
            entry = script[agent_calls[side] - 1]
            usage = { prompt_tokens: 1000, completion_tokens: 500, total_tokens: 1500 }
            return { success: false, usage: usage, response: { error: { message: 'agent <boom>' } } } if entry == :agent_error && side == :context

            message = { 'role' => 'assistant', 'content' => "#{side.upcase}-ANSWER" }
            message['tool_calls'] = [{ 'id' => 'c1', 'function' => { 'name' => 'read_file', 'arguments' => '{"path":"task.md"}' } }] if Array(entry).include?(side)
            { success: true, usage: usage, response: { message: message } }
          end

          def judge(prompt)
            judge_prompts << prompt
            side = prompt.include?('BASELINE-ANSWER') ? :baseline : :context
            judge_calls[side] += 1
            entry = script.reject { |item| item == :agent_error }[judge_calls[side] - 1]
            return { success: false, response: { error: { message: 'judge boom' } } } if entry == :judge_error

            score = entry[side == :baseline ? 0 : 1]
            dimensions = { correctness: { score: score, max_score: 100, reasoning: "#{side} #{score}" } }
            { success: true, response: { message: { 'content' => { dimensions: dimensions }.to_json } } }
          end
        end
      end

      def setup
        @original_dir = Dir.pwd
        @original_env = ENV.to_h
        ENV.delete('SKILL_BENCH_OPENAI_API_KEY')
        ENV.delete('OPENAI_API_KEY')
        ENV['SKILL_BENCH_CACHE'] = '1'
        ResponseCache.clear
        Models::Config.instance_variable_set(:@loaded, nil)
        Clients::ProviderRegistry.stubs(:for).returns(ScriptedClient)
        Execution::Sandbox.any_instance.stubs(:docker_available?).returns(false)

        @tmp_dir = Dir.mktmpdir('repeat_runner_test')
        Dir.chdir(@tmp_dir)
        write_files
      end

      def teardown
        @restore_spawner&.call
        Dir.chdir(@original_dir)
        FileUtils.rm_rf(@tmp_dir)
        ResponseCache.clear
        Models::Config.instance_variable_set(:@loaded, nil)
        ENV.clear
        ENV.update(@original_env)
      end

      def test_runs_both_agents_and_the_judge_every_time_with_the_cache_on
        run_eval([60, 80], [50, 85], [55, 60])

        assert_equal({ baseline: 3, context: 3 }, ScriptedClient.agent_calls)
        assert_equal({ baseline: 3, context: 3 }, ScriptedClient.judge_calls)
      end

      def test_repeats_leave_the_entries_of_a_concurrent_eval_in_the_cache
        ready = Queue.new
        repeated = Queue.new
        stored = 'reply'
        fresh = 'asked again'
        other_eval = Thread.new do
          ResponseCache.fetch('other-eval') { stored }
          ready << true
          repeated.pop
          ResponseCache.fetch('other-eval') { fresh }
        end
        ready.pop
        run_eval([60, 80], [50, 85])
        repeated << true

        assert_same stored, other_eval.value
      end

      def test_reports_mean_min_and_max_and_bases_the_verdict_on_the_mean
        result = run_eval([60, 80], [50, 85], [55, 60])
        runs = result[:response][:runs]

        assert result[:success]
        assert_equal 'gpt-4o', result[:model]
        assert_equal({ mean: 55.0, min: 50, max: 60 }, runs[:baseline])
        assert_equal({ mean: 75.0, min: 60, max: 85 }, runs[:context])
        assert_equal({ mean: 20.0, min: 5, max: 35 }, runs[:delta])
        assert result[:response][:report].verdict
        assert_equal([80, 85, 60], runs[:results].map { |run| run[:response][:report].context_total })
      end

      def test_tokens_and_cost_cover_all_runs
        result = run_eval([60, 80], [50, 85], [55, 60])

        assert_equal({ prompt_tokens: 6000, completion_tokens: 3000, total_tokens: 9000 }, result[:tokens])
        assert_in_delta 0.045, result[:cost]
      end

      def test_failed_runs_are_reported_and_still_counted_in_usage
        result = run_eval([60, 80], :judge_error, :agent_error, [50, 90])
        runs = result[:response][:runs]

        assert result[:success]
        assert_equal [4, 2], runs.values_at(:requested, :completed)
        assert_equal(
          [{ run: 2, message: 'judge boom' }, { run: 3, message: 'Context agent failed: agent <boom>' }],
          runs[:failures]
        )
        assert_in_delta 85.0, result[:response][:report].context_total
        assert_equal 12_000, result[:tokens][:total_tokens]
        assert_in_delta 0.06, result[:cost]
      end

      def test_returns_one_error_when_every_run_fails
        result = run_eval(:judge_error, :judge_error)

        refute result[:success]
        assert_equal 'gpt-4o', result[:model]
        assert_equal 'All 2 runs failed: judge boom', result[:response][:error][:message]
        assert_equal 6000, result[:tokens][:total_tokens]
        refute_path_exists '.skill-bench-trends.json'
      end

      def test_a_later_run_that_raises_does_not_discard_the_others
        ContextLoaderService.stubs(:call).returns('Skill').then.raises(StandardError, 'disk gone')
        result = run_eval([60, 80], [60, 80])

        assert result[:success]
        assert_equal [{ run: 2, message: 'disk gone' }], result[:response][:runs][:failures]
      end

      def test_a_first_run_that_crashes_does_not_discard_the_others
        crash_first_run
        result = run_eval([60, 80], [60, 80], runs: 3)

        assert result[:success]
        assert_equal([1], result[:response][:runs][:failures].map { |failure| failure[:run] })
        assert_equal 2, result[:response][:runs][:completed]
        assert_equal 'test-eval', result[:eval_name]
      end

      def test_a_crash_followed_by_a_failed_run_returns_an_error_with_metadata
        crash_first_run
        result = run_eval(:judge_error, runs: 2)

        refute result[:success]
        assert_equal 'test-eval', result[:eval_name]
        assert_equal([1, 2], result[:response][:runs][:failures].map { |failure| failure[:run] })
      end

      def test_setup_mistakes_still_raise
        ScriptedClient.reset([])

        assert_raises(ArgumentError) { RepeatRunnerService.call(runs: 3, eval_name: 'test-eval', skill_names: ['missing']) }
      end

      def test_records_one_trend_entry_with_the_mean
        run_eval([60, 80], [50, 85], [55, 60])
        history = JSON.parse(File.read('.skill-bench-trends.json'))

        assert_equal 1, history.size
        assert_equal ['evals/test-eval', ['skills/test-skill'], 'openai', 'gpt-4o'], history.first.values_at('eval_name', 'skill_names', 'provider', 'model')
        assert_in_delta 75.0, history.first['context_total']
      end

      def test_a_mean_with_a_cut_off_repeat_stays_out_of_the_trend_history
        result = run_eval([60, 80], [50, 85, :context], [55, 60])

        assert result[:success]
        assert_nil result[:response][:trend]
        refute_path_exists '.skill-bench-trends.json'
      end

      def test_a_run_cut_off_in_any_repeat_is_flagged_in_every_output_format
        result = run_eval([60, 80], [50, 85, :context], [55, 60, :baseline])
        batch = { results: [result], summary: { passed: 1, failed: 0, total: 1 } }
        note = 'Cut off at the step limit (max_iterations): baseline, context'

        assert_equal %w[baseline context], result[:cut_off]
        assert_equal([[], ['context'], ['baseline']], result[:response][:runs][:results].map { |run| run[:cut_off] })
        %i[human html].each { |format| assert_includes SkillBench::OutputFormatter.format(result, format: format), note, format }
        assert_equal %w[baseline context], JSON.parse(SkillBench::OutputFormatter.format(result, format: :json))['cut_off']
        assert_includes SkillBench::OutputFormatter.format_batch(batch), note
        assert_equal ['test-eval'], JSON.parse(SummaryFormatter.format(batch))['cut_off']
      end

      def test_junit_puts_the_cut_off_note_and_the_spread_in_one_system_out
        junit = SkillBench::OutputFormatter.format(run_eval([60, 80, :context], [60, 80]), format: :junit)

        assert_equal 1, junit.scan('<system-out>').size
        assert_includes junit, '<system-out>Cut off at the step limit (max_iterations): context; 2 of 2 runs completed; '
      end

      def test_repeats_that_finish_are_not_flagged_as_cut_off
        assert_equal [], run_eval([60, 80], [60, 80])[:cut_off]
      end

      def test_every_repeat_sends_the_follow_ups_to_both_agents_and_the_judge
        File.write('evals/test-eval/follow_ups.json', ['And now?'].to_json)
        result = run_eval([60, 80], [50, 85])

        assert_equal 2, result[:response][:runs][:completed]
        assert_equal({ baseline: ['Test task', 'And now?'] * 2, context: ['Test task', 'And now?'] * 2 }, ScriptedClient.user_messages)
        assert_equal({ baseline: 2, context: 2 }, ScriptedClient.judge_calls)
        prompts = Array.new(ScriptedClient.judge_prompts.size) { ScriptedClient.judge_prompts.pop }

        assert(prompts.all? { |prompt| prompt.include?('And now?') })
        assert_equal 12_000, result[:tokens][:total_tokens]
      end

      def test_one_run_is_a_plain_runner_service_call
        options = { eval_name: 'test-eval', skill_names: ['test-skill'] }
        RunnerService.expects(:call).with(**options).returns(:untouched)

        assert_equal :untouched, RepeatRunnerService.call(runs: 1, **options)
      end

      def test_rejects_a_run_count_below_one
        [0, -1].each do |runs|
          error = assert_raises(ArgumentError) { RepeatRunnerService.call(runs: runs, eval_name: 'test-eval', skill_names: ['test-skill']) }

          assert_equal 'runs must be at least 1', error.message
        end
      end

      def test_cli_human_output_shows_the_spread_and_failures
        human = run_cli('--format=human')

        assert_includes human, '=== RUNS (2 of 3 runs completed) ==='
        assert_match(/Baseline +55\.0 +50 +60$/, human)
        assert_match(/Context +82\.5 +80 +85$/, human)
        assert_match(/Delta +\+27\.5 +\+20 +\+35$/, human)
        assert_includes human, 'Run 2 failed: Context agent failed: agent <boom>'
        assert_includes human, 'Tokens: 9000'
      end

      def test_cli_machine_formats_carry_the_spread_and_failures
        json = JSON.parse(run_cli('--format=json'))
        junit = run_cli('--format=junit')
        html = run_cli('--format=html')

        assert_in_delta 27.5, json.dig('response', 'runs', 'delta', 'mean')
        assert_equal 80, json.dig('response', 'runs', 'results', 0, 'response', 'report', 'context_total')

        assert_includes junit, '<system-out>2 of 3 runs completed; baseline 55.0 (50 to 60); context 82.5 (80 to 85); ' \
                               'delta +27.5 (+20 to +35); Run 2 failed: Context agent failed: agent &lt;boom&gt;</system-out>'
        assert_includes html, '<td>Delta</td><td>+27.5</td><td>+20</td><td>+35</td>'
        assert_includes html, 'Run 2 failed: Context agent failed: agent &lt;boom&gt;'
      end

      def test_cli_reports_the_spread_in_batch_output
        human = run_cli('--all')
        summary = JSON.parse(run_cli('--all', '--summary'))

        assert_includes human, 'PASS  evals/test-eval — 2 of 3 runs completed; baseline 55.0 (50 to 60)'
        assert_equal 9000, summary['tokens']
        assert_in_delta 27.5, summary['worst_delta']['delta']
        assert_equal 'evals/test-eval', summary['runs'].first['eval_name']
        assert_equal({ 'mean' => 82.5, 'min' => 80, 'max' => 85 }, summary['runs'].first['context'])
        refute summary['runs'].first.key?('results')
      end

      def test_cli_rejects_a_run_count_that_is_not_a_positive_integer
        ScriptedClient.reset([])

        ['0', '-1', 'x', '1.5'].each do |value|
          _out, err = capture_io { assert_equal 1, Cli::RunCommand.call(['test-eval', '--skill=test-skill', "--runs=#{value}"]) }

          assert_includes err, '--runs'
        end
        assert_empty ScriptedClient.agent_calls
      end

      private

      # The result AgentSpawnerService returns when its sandbox raises; RunnerService raises on it.
      def crash_first_run
        sandbox_error = { result: '', status: :error, usage: {}, raw_response: { error: 'no space left' }, iterations: [] }
        run = AgentSpawnerService.method(:call)
        calls = Queue.new
        AgentSpawnerService.define_singleton_method(:call) do |*args|
          calls << true
          calls.size <= 2 ? sandbox_error : run.call(*args)
        end
        @restore_spawner = -> { AgentSpawnerService.define_singleton_method(:call, run) }
      end

      def run_eval(*script, runs: script.size)
        ScriptedClient.reset(script)
        RepeatRunnerService.call(runs: runs, eval_name: 'test-eval', skill_names: ['test-skill'])
      end

      def run_cli(*flags)
        ScriptedClient.reset([[60, 80], :agent_error, [50, 85]])
        args = flags.include?('--all') ? flags : ['test-eval', *flags]
        out, = capture_io { assert_equal 0, Cli::RunCommand.call([*args, '--skill=test-skill', '--runs=3']) }
        out
      end

      def write_files
        FileUtils.mkdir_p(['evals/test-eval', 'skills/test-skill'])
        dimensions = { correctness: 30, skill_adherence: 25, code_quality: 20, test_coverage: 15, documentation: 10 }
        criteria = { pass_threshold: 70, minimum_delta: 10, dimensions: dimensions.map { |name, max| { name: name, max_score: max } } }
        File.write('evals/test-eval/task.md', 'Test task')
        File.write('evals/test-eval/criteria.json', criteria.to_json)
        File.write('skills/test-skill/SKILL.md', 'Test skill')
        File.write('skill-bench.json', { provider: 'openai', max_execution_time: 30, config: { api_key: 'fake-key', model: 'gpt-4o', max_iterations: 3 } }.to_json)
      end
    end
  end
end
