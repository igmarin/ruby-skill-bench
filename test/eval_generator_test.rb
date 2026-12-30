# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class EvalGeneratorTest < Minitest::Test
    def setup
      @tmp_dir = Dir.mktmpdir('eval_generator_test')
      @original_dir = Dir.pwd
      Dir.chdir(@tmp_dir)
      forget_config

      FileUtils.mkdir_p('skills/test-skill')
      File.write('skills/test-skill/SKILL.md', '# Test Skill\n\nThis skill creates service objects.')
    end

    def teardown
      Dir.chdir(@original_dir)
      FileUtils.rm_rf(@tmp_dir)
      forget_config
    end

    def test_generates_eval_from_skill_via_mock_fallback
      assert_writes_the_generic_template_without_a_request

      criteria = JSON.parse(File.read('evals/test-skill-eval/criteria.json'))

      assert criteria['dimensions']
      assert_equal 5, criteria['dimensions'].size
      assert criteria['pass_threshold']
      assert criteria['minimum_delta']
    end

    def test_mock_provider_writes_the_generic_template_without_a_request
      File.write('skill-bench.json', '{"provider": "mock"}')

      assert_writes_the_generic_template_without_a_request
    end

    def test_an_unusable_config_fails_with_the_message_of_run_and_writes_nothing
      write_eval_for_run
      SkillBench::Clients::ProviderRegistry.expects(:for).never

      {
        '{ "provider": oops' => 'is not valid JSON',
        '{"max_execution_time": 30}' => 'has no "provider"',
        '{"provider": "nope"}' => 'Invalid provider name: nope'
      }.each do |content, fragment|
        forget_config
        File.write('skill-bench.json', content)
        expected = Services::RunnerService.call(eval_name: 'a', skill_names: ['test-skill'])[:response][:error][:message]

        result = nil
        # The message is the whole report, as in `run`: no log line or backtrace before it.
        _out, err = capture_io { result = Evaluation::Generator.new(skill_name: 'test-skill', eval_name: 'test-skill-eval').call }

        assert_empty err, content
        refute result[:success], content
        assert_equal expected, result[:response][:error][:message], content
        assert_includes expected, fragment, content
        refute_path_exists 'evals/test-skill-eval', content
        assert_not_requested :any, /.*/
      end
    end

    # A link that leads nowhere, or to itself, is a broken config, not a missing one.
    def test_a_broken_config_link_fails_with_the_message_of_run_and_writes_nothing
      write_eval_for_run

      %w[missing.json skill-bench.json].each do |target|
        forget_config
        FileUtils.rm_f('skill-bench.json')
        File.symlink(target, 'skill-bench.json')
        expected = Services::RunnerService.call(eval_name: 'a', skill_names: ['test-skill'])[:response][:error][:message]

        result = nil
        capture_io { result = Evaluation::Generator.new(skill_name: 'test-skill', eval_name: 'test-skill-eval').call }

        refute result[:success], target
        assert_equal expected, result[:response][:error][:message], target
        refute_path_exists 'evals/test-skill-eval', target
      end
    end

    def test_generates_eval_from_skill_via_provider_client
      generator = Evaluation::Generator.new(skill_name: 'test-skill', eval_name: 'test-skill-client')

      mock_provider = Struct.new(:name, :runtime, :llm, :merged_config).new('test', 'test', 'test', {})
      generator.stubs(:load_provider).returns(mock_provider)
      SkillBench::Clients::ProviderRegistry.expects(:for).at_least_once.returns(MockLLMClient)
      result = generator.call

      assert result[:success]
      assert_path_exists 'evals/test-skill-client/task.md'
      assert_path_exists 'evals/test-skill-client/criteria.json'
    end

    def test_generates_eval_when_the_reply_reasons_before_the_json
      reply = MockLLMClient.call(system_prompt: '', messages: [])
      result = generate_from("The skill uses `{ success: }` hashes.\n\n```json\n#{reply[:result]}```\n")

      assert result[:success]
      assert_equal 'Create a service object that validates user input.', File.read('evals/test-skill-reply/task.md')
    end

    def test_returns_error_when_the_reply_has_no_final_json
      result = generate_from('I cannot design an eval for this skill.')

      refute result[:success]
      assert_match(/Failed to parse generated eval/, result[:response][:error][:message])
      refute_path_exists 'evals/test-skill-reply'
    end

    def test_returns_error_when_the_reply_is_json_but_not_an_object
      result = generate_from("[]\n```")

      refute result[:success]
      assert_match(/expected a JSON object/, result[:response][:error][:message])
      refute_path_exists 'evals/test-skill-reply'
    end

    def test_returns_error_when_skill_missing
      generator = Evaluation::Generator.new(skill_name: 'missing', eval_name: 'test-eval')

      result = generator.call

      refute result[:success]
      assert_match(/Skill not found/, result[:response][:error][:message])
    end

    def test_returns_error_when_eval_name_contains_path_traversal
      generator = Evaluation::Generator.new(skill_name: 'test-skill', eval_name: '../../../etc/cron')

      result = generator.call

      refute result[:success]
      assert_match(/Invalid eval name/, result[:response][:error][:message])
    end

    def test_refuses_an_existing_eval_before_the_paid_request
      FileUtils.mkdir_p('evals/test-skill-reply')
      Evaluation::Generator.any_instance.expects(:load_provider).never

      result = Evaluation::Generator.new(skill_name: 'test-skill', eval_name: 'test-skill-reply').call

      refute result[:success]
      assert_equal 'evals/test-skill-reply already exists. Use --force to overwrite.', result[:response][:error][:message]
    end

    def test_writes_nothing_when_the_criteria_are_invalid
      [criteria_reply(correctness: 50), criteria_reply(correctness: 100)].each do |reply|
        result = generate_from(reply)

        refute result[:success]
        refute_path_exists 'evals/test-skill-reply'
      end
    end

    def test_invalid_criteria_with_force_keep_the_existing_eval
      write_existing_eval

      result = generate_from(criteria_reply(correctness: 50), force: true)

      refute result[:success]
      assert_equal 'mine', File.read('evals/test-skill-reply/task.md')
      assert_equal 'mine', File.read('evals/test-skill-reply/fixture.rb')
    end

    def test_a_reply_without_a_task_writes_nothing
      valid = { correctness: 30, skill_adherence: 25, code_quality: 20, test_coverage: 15, documentation: 10 }
      reply = JSON.parse(criteria_reply(valid))
      write_existing_eval

      [reply.except('task'), reply.merge('task' => " \n"), reply.merge('task' => ['a list'])].each do |data|
        result = generate_from(JSON.generate(data), force: true)

        refute result[:success]
        assert_match(/no task/, result[:response][:error][:message])
        assert_equal 'mine', File.read('evals/test-skill-reply/task.md')
      end
    end

    def test_force_replaces_the_task_and_criteria_only
      write_existing_eval
      reply = MockLLMClient.call(system_prompt: '', messages: [])[:result]

      assert generate_from(reply, force: true)[:success]
      assert_equal 'Create a service object that validates user input.', File.read('evals/test-skill-reply/task.md')
      assert_equal 'mine', File.read('evals/test-skill-reply/fixture.rb')
    end

    private

    # The parsed config is cached by path and mtime.
    def forget_config
      Models::Config.instance_variable_set(:@loaded, nil)
    end

    def assert_writes_the_generic_template_without_a_request
      SkillBench::Clients::ProviderRegistry.expects(:for).never

      result = Evaluation::Generator.new(skill_name: 'test-skill', eval_name: 'test-skill-eval').call

      assert result[:success]
      assert_equal 'Apply the skill patterns to solve a representative task.', File.read('evals/test-skill-eval/task.md')
      assert_path_exists 'evals/test-skill-eval/criteria.json'
      assert_not_requested :any, /.*/
    end

    def write_eval_for_run
      FileUtils.mkdir_p('evals/a')
      File.write('evals/a/task.md', 'Task')
      File.write('evals/a/criteria.json',
                 criteria_reply(correctness: 30, skill_adherence: 25, code_quality: 20, test_coverage: 15, documentation: 10))
    end

    def write_existing_eval
      FileUtils.mkdir_p('evals/test-skill-reply')
      %w[task.md fixture.rb].each { |file| File.write("evals/test-skill-reply/#{file}", 'mine') }
    end

    def criteria_reply(scores)
      dimensions = scores.map { |name, max_score| { name: name, max_score: max_score } }
      JSON.generate(task: 'New task', dimensions: dimensions, pass_threshold: 70, minimum_delta: 10)
    end

    def generate_from(reply, **)
      generator = Evaluation::Generator.new(skill_name: 'test-skill', eval_name: 'test-skill-reply', **)
      generator.stubs(:load_provider).returns(stub(name: 'test', runtime: 'test', llm: 'test', merged_config: {}))
      client = stub(call: { success: true, result: reply })
      SkillBench::Clients::ProviderRegistry.stubs(:for).returns(client)
      generator.call
    end

    module MockLLMClient
      # rubocop:disable Lint/UnusedMethodArgument
      def self.call(system_prompt:, messages:, **)
        # rubocop:enable Lint/UnusedMethodArgument
        {
          success: true,
          result: <<~JSON,
            {
              "task": "Create a service object that validates user input.",
              "context": "Evaluate service object creation skill",
              "dimensions": [
                { "name": "correctness", "max_score": 30 },
                { "name": "skill_adherence", "max_score": 25 },
                { "name": "code_quality", "max_score": 20 },
                { "name": "test_coverage", "max_score": 15 },
                { "name": "documentation", "max_score": 10 }
              ],
              "pass_threshold": 70,
              "minimum_delta": 10
            }
          JSON
          response: { choices: [{ message: { content: '{}' } }] },
          usage: {}
        }
      end
    end
  end
end
