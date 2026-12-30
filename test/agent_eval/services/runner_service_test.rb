# frozen_string_literal: true

require 'test_helper'
require 'json'

module SkillBench
  module Services
    class RunnerServiceTest < Minitest::Test
      REPLY_USAGE = { prompt_tokens: 1000, completion_tokens: 500, total_tokens: 1500 }.freeze
      private_constant :REPLY_USAGE

      def setup
        @original_dir = Dir.pwd
        @original_env = ENV.to_h
        ENV.delete('SKILL_BENCH_OPENAI_API_KEY')
        ENV.delete('OPENAI_API_KEY')

        @tmp_dir = Dir.mktmpdir('runner_service_test')
        @eval_dir = File.join(@tmp_dir, 'evals', 'test-eval')
        FileUtils.mkpath(@eval_dir)
        File.write(File.join(@eval_dir, 'task.md'), 'Test task')
        File.write(File.join(@eval_dir, 'criteria.json'), valid_criteria_json)

        @skill_dir = File.join(@tmp_dir, 'skills', 'test-skill')
        FileUtils.mkpath(@skill_dir)
        File.write(File.join(@skill_dir, 'SKILL.md'), 'Test skill')

        Dir.chdir(@tmp_dir)
      end

      def teardown
        Dir.chdir(@original_dir)
        FileUtils.rm_rf(@tmp_dir)
        ENV.clear
        ENV.update(@original_env)
        super # webmock/minitest resets the recorded requests here
      end

      def test_call_returns_result_for_mock_provider
        write_mock_config

        SkillBench::Evaluation::Runner.expects(:call).returns({
                                                                success: true,
                                                                response: {
                                                                  report: Struct.new(:verdict, :baseline_total, :context_total, :deltas,
                                                                                     keyword_init: true).new(
                                                                                       verdict: true,
                                                                                       baseline_total: 30,
                                                                                       context_total: 80,
                                                                                       deltas: { 'correctness' => 16 }
                                                                                     )
                                                                }
                                                              })

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        assert result[:success]
        assert result[:response][:report].verdict
      end

      def test_success_result_includes_metadata
        write_mock_config

        SkillBench::Evaluation::Runner.expects(:call).returns({
                                                                success: true,
                                                                response: {
                                                                  report: Struct.new(:verdict, :baseline_total, :context_total, :deltas,
                                                                                     keyword_init: true).new(
                                                                                       verdict: true,
                                                                                       baseline_total: 30,
                                                                                       context_total: 80,
                                                                                       deltas: { 'correctness' => 16 }
                                                                                     )
                                                                }
                                                              })

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        assert result[:success]
        assert_equal 'test-eval', result[:eval_name]
        assert_equal 'test-skill', result[:skill_name]
        assert_equal %w[mock mock], result.values_at(:provider_name, :model)
      end

      def test_success_result_includes_tokens_and_cost_for_mock
        write_mock_config

        SkillBench::Evaluation::Runner.expects(:call).returns({
                                                                success: true,
                                                                response: {
                                                                  report: Struct.new(:verdict, :baseline_total, :context_total, :deltas,
                                                                                     keyword_init: true).new(
                                                                                       verdict: true,
                                                                                       baseline_total: 30,
                                                                                       context_total: 80,
                                                                                       deltas: { 'correctness' => 16 }
                                                                                     )
                                                                }
                                                              })

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        assert result[:success]
        # Mock runs return no real usage: tokens sum to zero and cost is unknown.
        assert_equal({ prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 }, result[:tokens])
        assert_nil result[:cost]
      end

      def test_call_raises_when_eval_not_found
        write_mock_config

        assert_raises(Errno::ENOENT) do
          RunnerService.call(
            eval_name: 'nonexistent',
            skill_names: ['test-skill']
          )
        end
      end

      def test_call_raises_when_skill_not_found
        write_mock_config

        assert_raises(ArgumentError) do
          RunnerService.call(
            eval_name: 'test-eval',
            skill_names: ['nonexistent']
          )
        end
      end

      def test_call_returns_config_error_without_scoring_when_config_not_found
        Models::Config.instance_variable_set(:@loaded, nil)
        SkillBench::Evaluation::Runner.expects(:call).never

        result = RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])

        refute result[:success]
        assert_equal 'none', result[:provider_name]
        assert_includes result[:response][:error][:message], 'skill-bench.json not found'
      end

      def test_call_returns_config_error_when_api_key_missing
        write_openai_config_without_key

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        refute result[:success]
        assert_equal 'test-eval', result[:eval_name]
        assert_equal 'test-skill', result[:skill_name]
        assert_includes result[:response][:error][:message], 'API key not found'
      end

      def test_call_returns_error_result_with_metadata_on_agent_failure
        write_openai_config

        SkillBench::Clients::ProviderRegistry.stubs(:for).returns(FakeFailingClient)

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        refute result[:success]
        assert_equal 'test-eval', result[:eval_name]
        assert_equal 'test-skill', result[:skill_name]
        assert_includes result[:response][:error][:message], 'Baseline'
      end

      def test_sandbox_error_keeps_its_message_and_is_in_junit_output
        write_openai_config
        SkillBench::Execution::Sandbox.stubs(:run).raises(RuntimeError, 'Docker daemon is not running')

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        refute result[:success]

        message = 'Baseline agent failed: Docker daemon is not running'

        assert_equal message, result[:response][:error][:message]
        assert_includes SkillBench::OutputFormatter.format(result, format: :junit), message
      end

      def test_call_enriches_evaluation_runner_error_with_metadata
        write_mock_config

        SkillBench::Evaluation::Runner.expects(:call).returns({
                                                                success: false,
                                                                response: { error: { message: 'Judge error' } }
                                                              })

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        refute result[:success]
        assert_equal 'test-eval', result[:eval_name]
        assert_equal 'test-skill', result[:skill_name]
        assert_equal 'mock', result[:provider_name]
        assert_includes result[:response][:error][:message], 'Judge error'
      end

      def test_call_resolves_eval_with_full_path
        write_mock_config

        SkillBench::Evaluation::Runner.expects(:call).returns({
                                                                success: true,
                                                                response: {
                                                                  report: Struct.new(:verdict, :baseline_total, :context_total, :deltas,
                                                                                     keyword_init: true).new(
                                                                                       verdict: true, baseline_total: 30, context_total: 80, deltas: {}
                                                                                     )
                                                                }
                                                              })

        result = RunnerService.call(
          eval_name: 'evals/test-eval',
          skill_names: ['test-skill']
        )

        assert result[:success]
      end

      def test_returns_error_when_skill_context_is_empty
        write_mock_config

        FileUtils.rm_rf(File.join(@skill_dir, 'SKILL.md'))
        File.write(File.join(@skill_dir, 'SKILL.md'), '')

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        refute result[:success]
        assert_includes result[:response][:error][:message], 'Skill context is empty'
        assert_equal 'test-eval', result[:eval_name]
        assert_equal 'test-skill', result[:skill_name]
      end

      def test_uses_context_hydrator_for_skill_bundle_xml_mode
        write_mock_config

        File.write(File.join(@eval_dir, 'metadata.json'), {
          'context_mode' => 'skill_bundle_xml'
        }.to_json)

        source_dir = File.join(@eval_dir, 'source')
        FileUtils.mkdir_p(source_dir)
        File.write(File.join(source_dir, 'app.rb'), '# frozen_string_literal: true')

        SkillBench::Execution::ContextHydrator.expects(:call).once.with do |args|
          args[:source_path] == 'evals/test-eval/source' && args[:base_path].is_a?(Pathname)
        end.returns({
                      success: true,
                      response: { context: '<agent_context><file path="app.rb">content</file></agent_context>' }
                    })

        SkillBench::Evaluation::Runner.expects(:call).returns({
                                                                success: true,
                                                                response: {
                                                                  report: Struct.new(:verdict, :baseline_total, :context_total, :deltas,
                                                                                     keyword_init: true).new(
                                                                                       verdict: true, baseline_total: 30, context_total: 80, deltas: {}
                                                                                     )
                                                                }
                                                              })

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        assert result[:success]
      end

      def test_agents_get_the_same_prompt_apart_from_the_skill_section
        write_mock_config
        File.write(File.join(@eval_dir, 'metadata.json'), { 'context_mode' => 'skill_bundle_xml' }.to_json)
        FileUtils.mkdir_p(File.join(@eval_dir, 'source'))
        File.write(File.join(@eval_dir, 'source', 'app.rb'), 'SOURCE_SENTINEL')

        prompts = Queue.new
        AgentSpawnerService.stubs(:call).with { |_evaluation, prompt, *| prompts << prompt }
                           .returns({ result: 'mock result', status: :error })

        RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])
        baseline, context = Array.new(prompts.size) { prompts.pop }.sort_by(&:length)

        assert_includes baseline, 'SOURCE_SENTINEL'
        assert_equal "#{baseline}\n## Skill Instructions\nTest skill\n", context
      end

      def test_agents_share_one_read_of_the_source_files
        write_mock_config
        File.write(File.join(@eval_dir, 'metadata.json'), { 'context_mode' => 'skill_bundle_xml' }.to_json)
        FileUtils.mkdir_p(File.join(@eval_dir, 'source'))

        # A second read would see different files.
        SkillBench::Execution::ContextHydrator.stubs(:call).returns(
          { success: true, response: { context: 'FIRST_READ' } },
          { success: true, response: { context: 'SECOND_READ' } }
        )
        prompts = Queue.new
        AgentSpawnerService.stubs(:call).with { |_evaluation, prompt, *| prompts << prompt }
                           .returns({ result: 'mock result', status: :error })

        RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])
        baseline, context = Array.new(prompts.size) { prompts.pop }.sort_by(&:length)

        assert_includes baseline, 'FIRST_READ'
        assert_equal "#{baseline}\n## Skill Instructions\nTest skill\n", context
      end

      def test_falls_back_to_skill_md_when_source_dir_missing
        write_mock_config

        File.write(File.join(@eval_dir, 'metadata.json'), {
          'context_mode' => 'skill_bundle_xml'
        }.to_json)

        SkillBench::Execution::ContextHydrator.expects(:call).never

        SkillBench::Evaluation::Runner.expects(:call).returns({
                                                                success: true,
                                                                response: {
                                                                  report: Struct.new(:verdict, :baseline_total, :context_total, :deltas,
                                                                                     keyword_init: true).new(
                                                                                       verdict: true, baseline_total: 30, context_total: 80, deltas: {}
                                                                                     )
                                                                }
                                                              })

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        assert result[:success]
      end

      def test_call_returns_baseline_and_context_iterations
        write_openai_config
        stub_react_agent_with_iterations
        stub_trend_tracker

        SkillBench::Evaluation::Runner.expects(:call).returns({
                                                                success: true,
                                                                response: {
                                                                  report: Struct.new(:verdict, :baseline_total, :context_total, :deltas,
                                                                                     keyword_init: true).new(
                                                                                       verdict: true, baseline_total: 30, context_total: 80, deltas: {}
                                                                                     )
                                                                }
                                                              })

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        assert result[:success]
        assert result[:response][:baseline_iterations]
        assert result[:response][:context_iterations]
        assert_equal 2, result[:response][:baseline_iterations].length
        assert_equal 1, result[:response][:context_iterations].length

        first_baseline = result[:response][:baseline_iterations].first

        assert_equal 1, first_baseline[:step_number]
        assert_equal 'Read task', first_baseline[:thought]
        assert_equal %w[read_file], first_baseline[:tools_used]
      end

      def test_call_includes_diff_in_agent_output
        write_openai_config
        stub_react_agent_with_iterations
        stub_trend_tracker

        captured = { baseline: nil, context: nil }
        SkillBench::Evaluation::Runner.stubs(:call).with do |params|
          captured[:baseline] = params[:baseline_output]
          captured[:context] = params[:context_output]
          true
        end.returns({
                      success: true,
                      response: {
                        report: Struct.new(:verdict, :baseline_total, :context_total, :deltas,
                                           keyword_init: true).new(
                                             verdict: true, baseline_total: 30, context_total: 80, deltas: {}
                                           )
                      }
                    })

        RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        assert_equal 'Agent result', captured[:baseline][:final_message]
        assert_equal '+added line', captured[:baseline][:diff]
        assert_equal 'Agent result', captured[:context][:final_message]
      end

      def test_runs_baseline_and_context_with_distinct_outputs
        write_openai_config
        stub_trend_tracker

        Agent::ReactAgent.stubs(:call).with { |params| baseline_prompt?(params[:system_prompt]) }.returns(
          { success: true, response: { content: 'BASELINE ANSWER', iterations: [] } }
        )
        Agent::ReactAgent.stubs(:call).with { |params| !baseline_prompt?(params[:system_prompt]) }.returns(
          { success: true, response: { content: 'CONTEXT ANSWER', iterations: [] } }
        )
        Execution::Sandbox.any_instance.stubs(:capture_diff).returns('No code changes made.')

        captured = { baseline: nil, context: nil }
        SkillBench::Evaluation::Runner.stubs(:call).with do |params|
          captured[:baseline] = params[:baseline_output]
          captured[:context] = params[:context_output]
          true
        end.returns({
                      success: true,
                      response: {
                        report: Struct.new(:verdict, :baseline_total, :context_total, :deltas,
                                           keyword_init: true).new(
                                             verdict: true, baseline_total: 30, context_total: 80, deltas: {}
                                           )
                      }
                    })

        result = RunnerService.call(
          eval_name: 'test-eval',
          skill_names: ['test-skill']
        )

        # Both runs must execute and stay correctly attributed; this fails if
        # either run is dropped or both collapse onto the same prompt path.
        assert result[:success]
        assert_equal 'BASELINE ANSWER', captured[:baseline][:final_message]
        assert_equal 'CONTEXT ANSWER', captured[:context][:final_message]
      end

      def test_cut_off_run_is_judged_and_flagged_in_every_output_format
        write_openai_config
        stub_trend_tracker
        prompts = stub_judges
        stub_client { |system_prompt| system_prompt.include?('Test skill') ? final_reply('CONTEXT ANSWER') : tool_reply('BASELINE PROGRESS') }

        result = RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])

        assert result[:success]
        assert_equal ['baseline'], result[:cut_off]
        assert(prompts.any? { |prompt| prompt.include?('BASELINE PROGRESS') })
        assert(prompts.any? { |prompt| prompt.include?('CONTEXT ANSWER') })
        note = 'Cut off at the step limit (max_iterations): baseline'

        %i[human html junit].each do |format|
          assert_includes SkillBench::OutputFormatter.format(result, format: format), note, format
        end
        assert_equal ['baseline'], JSON.parse(SkillBench::OutputFormatter.format(result, format: :json))['cut_off']
      end

      def test_an_edit_during_a_run_is_not_credited_to_that_run
        write_openai_config
        stub_judges
        fingerprint = -> { JSON.parse(File.read('.skill-bench-trends.json')).last['skill_fingerprint'] }
        stub_client { final_reply('Done') }
        RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])
        before = fingerprint.call
        stub_client do
          File.write(File.join(@skill_dir, 'SKILL.md'), 'Edited')
          final_reply('Done')
        end
        RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])

        assert_equal before, fingerprint.call
      end

      # A partial score in the history would skew the next run's comparison.
      def test_cut_off_run_stays_out_of_the_trend_history
        write_openai_config
        stub_judges
        stub_client { |system_prompt| system_prompt.include?('Test skill') ? final_reply('Done') : tool_reply('working') }
        TrendTracker.any_instance.expects(:record).never

        result = RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])

        assert result[:success]
        assert_nil result[:response][:trend]
      end

      def test_failed_trend_write_keeps_the_scored_report
        write_openai_config
        stub_judges
        stub_client { final_reply('Done') }
        TrendTracker::Persistence.any_instance.stubs(:write).returns({ success: false, error: { message: 'Permission denied' } })
        result = nil

        _out, err = capture_io { result = RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill']) }

        assert result[:success]
        assert_equal 100, result[:response][:report].context_total
        assert_nil result[:response][:trend]
        assert_includes err, 'Permission denied'
      end

      def test_every_failed_run_keeps_its_usage_and_the_eval_name_as_typed
        write_openai_config(model: 'gpt-4o')
        paid = { usage: { prompt_tokens: 1000, completion_tokens: 500, total_tokens: 1500 } }
        judge_error = { success: false, response: { error: { message: 'judge boom' } } }
        SkillBench::Evaluation::Runner.stubs(:call).returns(judge_error)
        run = -> { RunnerService.call(eval_name: 'evals/test-eval', skill_names: ['test-skill']) }

        stub_client { final_reply('Done').merge(paid) }
        judge_failure = run.call
        stub_client { network_error.merge(paid) }
        agent_failure = run.call
        File.write(File.join(@skill_dir, 'SKILL.md'), '')
        empty_skill = run.call
        write_openai_config_without_key
        config_failure = run.call

        [judge_failure, agent_failure, empty_skill, config_failure].each do |result|
          refute result[:success]
          assert_equal 'evals/test-eval', result[:eval_name]
        end
        [judge_failure, agent_failure].each do |result|
          assert_equal 3000, result[:tokens][:total_tokens]
          assert_in_delta 2 * CostCalculator.call(**paid, model: 'gpt-4o'), result[:cost], 1e-9
        end
        assert_equal(['gpt-4o', 'gpt-4o', 'gpt-4o', nil], [judge_failure, agent_failure, empty_skill, config_failure].map { |result| result.fetch(:model) })
        [empty_skill, config_failure].each { |result| assert_equal 0, result[:tokens][:total_tokens] }
      end

      def test_tokens_and_cost_include_every_judge_request
        write_openai_config(model: 'gpt-4o')
        stub_trend_tracker
        usage = { prompt_tokens: 1000, completion_tokens: 500, total_tokens: 1500 }
        scores = { dimensions: { correctness: { score: 8, max_score: 30 } } }.to_json
        judge_replies = Queue.new.push('not json').push(scores).push(scores)
        stub_client do |system_prompt|
          final_reply(system_prompt.include?('objective judge') ? judge_replies.pop(true) : 'Done').merge(usage: usage)
        end

        scored = RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])
        4.times { judge_replies << 'not json' }
        failed = RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])

        assert scored[:success]
        assert_equal 7500, scored[:tokens][:total_tokens]
        assert_in_delta 5 * CostCalculator.call(usage: usage, model: 'gpt-4o'), scored[:cost], 1e-9
        refute failed[:success]
        assert_includes failed[:response][:error][:message], 'Invalid JSON'
        assert_equal 9000, failed[:tokens][:total_tokens]
        refute failed.key?(:judge_usage)
      end

      def test_a_second_call_does_not_add_the_usage_of_the_first
        write_openai_config
        stub_judges
        stub_trend_tracker
        stub_client { final_reply('Done').merge(usage: { total_tokens: 10 }) }
        runner = RunnerService.new(eval_name: 'test-eval', skill_names: ['test-skill'])

        assert_equal([20, 20], Array.new(2) { runner.call[:tokens][:total_tokens] })
      end

      def test_finished_runs_are_not_flagged_as_cut_off
        write_openai_config
        stub_trend_tracker
        stub_judges
        stub_client { final_reply('Done') }

        result = RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])

        assert_equal [], result[:cut_off]
        %i[human html junit].each do |format|
          refute_includes SkillBench::OutputFormatter.format(result, format: format), 'Cut off', format
        end
      end

      def test_provider_error_still_fails_when_the_other_run_is_cut_off
        write_openai_config
        stub_client { |system_prompt| system_prompt.include?('Test skill') ? network_error : tool_reply('working') }
        SkillBench::Evaluation::Runner.expects(:call).never

        result = RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])

        refute result[:success]
        assert_equal 'Context agent failed: Network Error: down', result[:response][:error][:message]
      end

      def test_judge_sees_the_tool_log_without_learning_which_run_had_the_skill
        write_openai_config
        stub_trend_tracker
        prompts = stub_judges
        stub_client do |system_prompt, messages|
          skilled = system_prompt.include?('Test skill')
          calls = [['read_file', { path: 'task.md' }], ['write_file', { path: ".git/#{'test-skill/' if skilled}draft.md", content: 'DRAFT' }]]
          calls.unshift(['read_file', { path: 'skills/test-skill/SKILL.md' }]) if skilled
          messages.size == 1 ? tool_reply('', calls) : final_reply('Done')
        end

        assert RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])[:success]

        assert_equal 2, prompts.size
        assert_equal 1, prompts.map { |prompt| prompt.gsub(/[0-9a-f]{32}/, 'S') }.uniq.size
        assert_includes prompts.first, "1. [success] read_file task.md\n2. [success] write_file .git/draft.md\n"
        assert_includes prompts.first, "--- .git/draft.md ---\nDRAFT\n"
        assert_includes prompts.first, 'Harness note: the run left no file changes, not counting gitignored files.'
        refute_includes prompts.first, 'No code changes made.'
      end

      def test_follow_ups_reach_both_agents_in_order_and_the_judge_sees_every_turn
        write_openai_config
        stub_trend_tracker
        File.write(File.join(@eval_dir, 'follow_ups.json'), '["Are you sure?", "Final word?"]')
        prompts = stub_judges
        sent = Queue.new
        stub_client do |system_prompt, messages|
          asked = messages.select { |message| message[:role] == 'user' }.map { |message| message[:content] }
          sent << [system_prompt.include?('Test skill'), asked]
          final_reply("Reply #{asked.size}")
        end

        assert RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])[:success]

        expected = [['Test task'], ['Test task', 'Are you sure?'], ['Test task', 'Are you sure?', 'Final word?']]
        requests = Array.new(sent.size) { sent.pop }

        [true, false].each { |skilled| assert_equal expected, requests.select { |run, _| run == skilled }.map(&:last) }
        prompts.each do |prompt|
          speakers = prompt.scan(/^### (Turn \d: \w+)$/).flatten

          assert_equal ['Turn 1: User', 'Turn 1: Agent', 'Turn 2: User', 'Turn 2: Agent', 'Turn 3: User', 'Turn 3: Agent'], speakers
        end
      end

      def test_editing_the_follow_ups_during_a_run_does_not_lose_the_run
        write_openai_config
        stub_trend_tracker
        stub_judges
        file = File.join(@eval_dir, 'follow_ups.json')
        File.write(file, '["Are you sure?"]')
        sent = Queue.new
        stub_client do |_, messages|
          sent << messages.last[:content] if messages.size > 1
          final_reply('Done')
        end
        # Each sandbox calls this before its agent starts.
        Execution::Sandbox.any_instance.stubs(:docker_available?).with { File.write(file, '["half-written') }.returns(false)

        assert RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])[:success]
        assert_equal ['Are you sure?'] * 2, Array.new(sent.size) { sent.pop }
      end

      def test_without_follow_ups_the_judge_sees_only_the_final_message
        write_openai_config
        stub_trend_tracker
        prompts = stub_judges
        stub_client { |_, messages| messages.size == 1 ? tool_reply('Looking') : final_reply('Done') }

        RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])

        assert_match(/## Agent Final Message\n\n<<FINAL_MESSAGE \h+>>\nDone\n/, prompts.first)
        assert_includes prompts.first, "\n1. [success] read_file task.md\n"
        refute_match(/## Conversation|Turn 1|\[turn/, prompts.first)
      end

      def test_a_cut_off_agent_reply_fails_the_run_and_is_not_recorded
        write_openai_config(model: 'gpt-4o')
        requests = stub_openai_replies(agent: 'length', judge: 'stop')

        result = RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])

        assert_cut_off_failure result, 'Baseline agent failed: Model stopped: length', replies: 2
        assert_equal({ agent: 2 }, requests.tally)
      end

      def test_a_judge_reply_cut_off_twice_fails_the_run_and_is_not_recorded
        write_openai_config(model: 'gpt-4o')
        requests = stub_openai_replies(agent: 'stop', judge: 'length')

        result = RunnerService.call(eval_name: 'test-eval', skill_names: ['test-skill'])

        assert_cut_off_failure result, 'Model stopped: length', replies: 6
        assert_equal({ agent: 2, judge: 4 }, requests.tally)
      end

      private

      # Answers agent and judge requests over HTTP with the given finish reasons.
      # Returns the list of who sent each request.
      def stub_openai_replies(finish_reasons)
        Execution::Sandbox.any_instance.stubs(:docker_available?).returns(false)
        requests = []
        stub_request(:post, 'https://api.openai.com/v1/chat/completions').to_return do |request|
          sender = JSON.parse(request.body)['messages'].first['content'].include?('objective judge') ? :judge : :agent
          requests << sender
          choice = { finish_reason: finish_reasons.fetch(sender), message: { role: 'assistant', content: 'Done' } }
          { status: 200, body: { choices: [choice], usage: REPLY_USAGE }.to_json, headers: { 'Content-Type' => 'application/json' } }
        end
        requests
      end

      def assert_cut_off_failure(result, message, replies:)
        refute result[:success]
        assert_equal message, result[:response][:error][:message]
        assert_equal replies * 1500, result[:tokens][:total_tokens]
        assert_in_delta replies * CostCalculator.call(usage: REPLY_USAGE, model: 'gpt-4o'), result[:cost], 1e-9
        refute result.key?(:finish_reason)
        refute_path_exists '.skill-bench-trends.json'
      end

      # Answers every agent request with the block's reply for its system prompt.
      # Tool calls have no side effects, so a tool_reply loops to the step limit.
      def stub_client
        Execution::Sandbox.any_instance.stubs(:docker_available?).returns(false)
        client = Object.new
        client.define_singleton_method(:call) { |system_prompt:, messages:, **| yield(system_prompt, messages) }
        SkillBench::Clients::ProviderRegistry.stubs(:for).returns(client)
      end

      # Scores every judge call and returns the prompts the judges received.
      def stub_judges
        prompts = []
        scores = { 'correctness' => 30, 'skill_adherence' => 25, 'code_quality' => 20, 'test_coverage' => 15, 'documentation' => 10 }
        json = JSON.generate(dimensions: scores.to_h { |name, max| [name, { score: max, max_score: max, reasoning: 'ok' }] }, overall_reasoning: 'ok')
        judged = Judge::Response.call(json: json)
        Judge::Judge.stubs(:call).with do |args|
          prompts << args[:prompt]
          true
        end.returns(judged)
        prompts
      end

      def final_reply(text)
        { success: true, usage: {}, response: { message: { 'role' => 'assistant', 'content' => text } } }
      end

      def tool_reply(text, calls = [['read_file', { path: 'task.md' }]])
        tool_calls = calls.map { |name, arguments| { 'id' => 'c1', 'function' => { 'name' => name, 'arguments' => arguments.to_json } } }
        { success: true, usage: {}, response: { message: { 'role' => 'assistant', 'content' => text, 'tool_calls' => tool_calls } } }
      end

      def network_error
        { success: false, usage: {}, response: { error: { message: 'Network Error: down' } } }
      end

      def stub_react_agent_with_iterations
        baseline_iterations = [
          { step_number: 1, thought: 'Read task', tools_used: %w[read_file], observation_summary: 'content' },
          { step_number: 2, thought: 'Done', tools_used: [], observation_summary: '' }
        ]
        context_iterations = [
          { step_number: 1, thought: 'Final', tools_used: [], observation_summary: '' }
        ]

        # The baseline and context runs execute concurrently, so invocation
        # order is non-deterministic. Key each stub on the system prompt
        # (only the context prompt has a skill section) instead of
        # relying on call order.
        Agent::ReactAgent.stubs(:call).with { |params| baseline_prompt?(params[:system_prompt]) }.returns(
          { success: true, response: { content: 'Agent result', iterations: baseline_iterations } }
        )
        Agent::ReactAgent.stubs(:call).with { |params| !baseline_prompt?(params[:system_prompt]) }.returns(
          { success: true, response: { content: 'Agent result', iterations: context_iterations } }
        )

        Execution::Sandbox.any_instance.stubs(:capture_diff).returns('+added line')
      end

      def baseline_prompt?(system_prompt)
        !system_prompt.to_s.include?('## Skill Instructions')
      end

      def stub_trend_tracker
        TrendTracker.any_instance.stubs(:trend_for).returns(nil)
        TrendTracker.any_instance.stubs(:record).returns({ success: true })
      end

      def write_mock_config
        Models::Config.instance_variable_set(:@loaded, nil)
        File.write(SkillBench::Config::CONFIG_FILENAME, JSON.generate({
                                                                        provider: 'mock',
                                                                        max_execution_time: 30,
                                                                        config: {}
                                                                      }))
      end

      def write_openai_config(**settings)
        Models::Config.instance_variable_set(:@loaded, nil)
        File.write(SkillBench::Config::CONFIG_FILENAME, JSON.generate({
                                                                        provider: 'openai',
                                                                        max_execution_time: 30,
                                                                        config: { api_key: 'fake-key', **settings }
                                                                      }))
      end

      def write_openai_config_without_key
        Models::Config.instance_variable_set(:@loaded, nil)
        File.write(SkillBench::Config::CONFIG_FILENAME, JSON.generate({
                                                                        provider: 'openai',
                                                                        max_execution_time: 30,
                                                                        config: { api_key: nil }
                                                                      }))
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

    class FakeFailingClient
      def self.call(**_kwargs)
        {
          success: false,
          response: { error: { message: 'connection refused' } },
          result: nil,
          usage: {}
        }
      end
    end
  end
end
