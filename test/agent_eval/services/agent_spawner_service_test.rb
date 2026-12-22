# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Services
    class AgentSpawnerServiceTest < Minitest::Test
      def setup
        @evaluation = Struct.new(:task, :path).new('Test task', '/path/to/eval')
        @system_prompt = 'You are an expert'
        @provider = Struct.new(:name, :runtime, :llm, :merged_config).new('mock', 'mock', 'mock', {})
        @config = {}
      end

      def test_call_returns_mock_result_for_mock_provider
        result = AgentSpawnerService.call(@evaluation, @system_prompt, @provider, @config)

        assert_equal :success, result[:status]
        assert_equal 'mock result', result[:result]
        assert_equal [], result[:iterations]
      end

      def test_call_returns_zero_usage_for_mock_provider
        result = AgentSpawnerService.call(@evaluation, @system_prompt, @provider, @config)

        assert_equal({ prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 }, result[:usage])
      end

      def test_call_surfaces_aggregated_agent_usage_for_real_provider
        tmp = Dir.mktmpdir('agent_spawner_test')
        begin
          File.write(File.join(tmp, 'app.rb'), "# frozen_string_literal: true\n")
          evaluation = Models::Eval.new(name: 'test-eval', path: tmp, task: 'Test task')
          provider = Struct.new(:name, :runtime, :llm, :merged_config).new('openai', 'openai', 'gpt-4o', {})
          config = { api_key: 'fake-key', model: 'gpt-4o' }

          Agent::ReactAgent.stubs(:call).returns(
            {
              success: true,
              response: {
                content: 'done',
                iterations: [],
                usage: { prompt_tokens: 100, completion_tokens: 50, total_tokens: 150 }
              }
            }
          )
          Execution::Sandbox.any_instance.stubs(:capture_diff).returns('No code changes made.')

          result = AgentSpawnerService.call(evaluation, @system_prompt, provider, config)

          assert_equal :success, result[:status]
          assert_equal({ prompt_tokens: 100, completion_tokens: 50, total_tokens: 150 }, result[:usage])
        ensure
          FileUtils.rm_rf(tmp)
        end
      end

      def test_call_passes_the_configured_step_limit_to_the_agent
        Dir.mktmpdir do |dir|
          File.write(File.join(dir, 'task.md'), 'Task')
          Execution::Sandbox.any_instance.stubs(:docker_available?).returns(false)
          evaluation = Models::Eval.new(name: 'test-eval', path: dir)
          provider = Struct.new(:name, :runtime, :llm, :merged_config).new('openai', 'openai', 'gpt-4o', {})
          Agent::ReactAgent.expects(:call).with { |params| params[:max_iterations] == 7 }.returns(success: true, response: {})

          result = AgentSpawnerService.call(evaluation, @system_prompt, provider, { max_iterations: 7 })

          assert_equal :success, result[:status]
        end
      end

      def test_call_returns_zero_usage_on_rescue
        evaluation = Struct.new(:task, :path).new('Test task', '/nonexistent/path/for/spawn')
        provider = Struct.new(:name, :runtime, :llm, :merged_config).new('openai', 'openai', 'gpt-4o', {})
        config = { api_key: 'fake-key', model: 'gpt-4o' }

        result = AgentSpawnerService.call(evaluation, @system_prompt, provider, config)

        assert_equal :error, result[:status]
        assert_equal({ prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 }, result[:usage])
      end
    end
  end
end
