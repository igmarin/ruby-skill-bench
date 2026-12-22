# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Services
    class JudgeParamsBuilderTest < Minitest::Test
      def setup
        @provider = Struct.new(:name, :runtime, :llm, :merged_config).new(
          'openai',
          'openai',
          'gpt-4',
          { api_key: 'test-key', model: 'gpt-4' }
        )
      end

      def test_call_builds_judge_params
        config = { api_key: 'test-key', model: 'gpt-4' }
        result = JudgeParamsBuilder.call(@provider, config)

        assert_equal 'test-key', result[:api_key]
        assert_equal 'gpt-4', result[:model]
        assert_equal :openai, result[:provider]
      end

      def test_call_uses_provider_llm_when_config_model_missing
        config = { api_key: 'test-key' }
        result = JudgeParamsBuilder.call(@provider, config)

        assert_equal 'test-key', result[:api_key]
        assert_equal 'gpt-4', result[:model]
        assert_equal :openai, result[:provider]
      end

      def test_the_judge_uses_the_gateway_of_the_agents
        config = { api_key: 'test-key', model: 'gpt-4', base_url: 'https://gateway.example' }
        params = JudgeParamsBuilder.call(@provider, config)
        gateway = stub_request(:post, %r{\Ahttps://gateway\.example/}).to_return(status: 200, body: '{}')

        Judge::Judge.call(prompt: 'Score this', client_params: params)

        assert_requested gateway
      end

      def test_the_judge_does_not_find_another_host_when_the_agents_have_none
        SkillBench::Config.stubs(:for_provider).returns({ base_url: 'https://other.example' })
        default = stub_request(:post, %r{\Ahttps://api\.openai\.com/}).to_return(status: 200, body: '{}')

        params = JudgeParamsBuilder.call(@provider, { api_key: 'test-key', model: 'gpt-4', base_url: nil })
        Judge::Judge.call(prompt: 'Score this', client_params: params)

        assert_requested default
      end

      def test_the_judge_applies_the_cleartext_check_to_the_gateway
        config = { api_key: 'test-key', model: 'gpt-4', base_url: 'http://gateway.example' }

        result = Judge::Judge.call(prompt: 'Score this', client_params: JudgeParamsBuilder.call(@provider, config))

        refute result[:success]
        assert_not_requested :any, /gateway/
      end

      def test_call_returns_empty_hash_for_mock_provider
        mock_provider = Struct.new(:name, :runtime, :llm, :merged_config).new('mock', 'mock', 'mock', {})
        config = { api_key: 'test-key' }
        result = JudgeParamsBuilder.call(mock_provider, config)

        assert_equal({ provider: :mock }, result)
      end

      def test_call_returns_empty_hash_when_config_nil
        result = JudgeParamsBuilder.call(@provider, nil)

        # When config is nil, it falls back to provider.merged_config
        assert_equal 'test-key', result[:api_key]
        assert_equal 'gpt-4', result[:model]
        assert_equal :openai, result[:provider]
      end

      def test_call_returns_empty_hash_on_error
        provider = Struct.new(:name, :runtime, :llm).new('openai', 'openai', 'gpt-4')
        provider.define_singleton_method(:merged_config) { raise StandardError, 'Config error' }

        result = JudgeParamsBuilder.call(provider, nil)

        assert_equal({}, result)
      end
    end
  end
end
