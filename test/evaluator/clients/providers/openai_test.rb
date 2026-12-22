# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Clients
    class OpenAITest < Minitest::Test
      def setup
        Config.reset
        Config.current_llm_provider = :openai # Ensure OpenAI is the current provider for these tests
      end

      def test_call_returns_message_content_on_success
        # Arrange
        stub_request(:post, 'https://api.openai.com/v1/chat/completions')
          .to_return(
            status: 200,
            body: { choices: [{ message: { content: 'Hello', role: 'assistant' } }] }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )

        # Act
        result = Providers::OpenAI.call(
          api_key: 'test_key',
          system_prompt: 'System',
          messages: [{ role: 'user', content: 'Hi' }],
          base_url: 'https://api.openai.com'
        )

        # Assert
        assert result[:success]
        assert_equal 'Hello', result[:response][:message]['content']
      end

      def test_call_returns_error_on_missing_api_key
        # Arrange
        # Config.api_key is nil by default unless set by ENV or setup block
        Config.setup do |config|
          config.set_provider_api_key(:openai, nil)
        end

        # Act
        result = Providers::OpenAI.call(
          api_key: nil, # Explicitly pass nil to ensure it's not picked up from ENV
          system_prompt: 'System',
          messages: []
        )

        # Assert
        refute result[:success]
        assert_equal 'API Key not set for Openai', result[:response][:error][:message]
      end

      def test_call_returns_error_on_api_failure
        # Arrange
        stub_request(:post, 'https://api.openai.com/v1/chat/completions')
          .to_return(
            status: 400,
            body: 'Bad Request'
          )

        # Act
        result = Providers::OpenAI.call(
          api_key: 'test_key',
          system_prompt: 'System',
          messages: [{ role: 'user', content: 'Hi' }],
          base_url: 'https://api.openai.com'
        )

        # Assert
        refute result[:success]
        assert_match(/API Request failed: 400 - Bad Request/, result[:response][:error][:message])
      end

      def test_models_that_need_it_get_tools_without_reasoning
        %w[gpt-6-luna gpt-6-sol gpt-6-luna-2026-10-14].each do |model|
          assert_equal 'none', request_body(model: model, tools: TOOLS)['reasoning_effort'], model
        end
      end

      def test_reasoning_effort_is_left_out_without_tools
        refute request_body(model: 'gpt-6-luna', tools: nil).key?('reasoning_effort')
      end

      def test_reasoning_effort_is_left_out_for_models_that_may_refuse_it
        %w[gpt-4o gpt-4.1 gpt-6.1-sol gpt-6.2-sol gpt-6-astra gpt-6-lunar].each do |model|
          refute request_body(model: model, tools: TOOLS).key?('reasoning_effort'), model
        end
      end

      TOOLS = [{ type: 'function', function: { name: 'read_file', parameters: {} } }].freeze
      private_constant :TOOLS

      private

      # Sends one request and returns its parsed body.
      def request_body(model:, tools:)
        sent = nil
        stub_request(:post, 'https://api.openai.com/v1/chat/completions')
          .with { |request| sent = JSON.parse(request.body) }
          .to_return(status: 200, body: { choices: [{ message: { content: 'Hi' } }] }.to_json)
        Providers::OpenAI.call(api_key: 'test_key', model: model, tools: tools, system_prompt: 'S',
                               messages: [{ role: 'user', content: 'Hi' }], base_url: 'https://api.openai.com')
        sent
      end
    end
  end
end
