# frozen_string_literal: true

require 'test_helper'
require 'faraday'
require 'json'

module SkillBench
  module Clients
    class BaseClientConfigTest < Minitest::Test
      def setup
        Config.reset
        @client_class = Class.new(BaseClient) do
          def provider_name
            :test_provider
          end

          def base_url
            'https://api.example.com'
          end

          def request_path
            '/v1/chat'
          end

          def valid_config?
            !@api_key.to_s.empty?
          end

          def config_error
            { success: false, response: { error: { message: 'Config error' } } }
          end

          def extract_message(body)
            choices = body[:choices] || body['choices']
            return nil unless choices&.any?

            choices.first[:message] || choices.first['message']
          end
        end
      end

      def test_self_call_delegates_to_instance
        result = { success: true, response: { message: 'test' } }
        @client_class.expects(:new).returns(mock(call: result))
        @client_class.call(system_prompt: 'test', messages: [])

        assert result[:success]
      end

      def test_call_returns_config_error_when_invalid
        client = @client_class.new(system_prompt: 'test', messages: [], api_key: '')
        result = client.call

        refute result[:success]
        assert_equal 'Config error', result[:response][:error][:message]
      end

      def test_call_returns_success_on_valid_config
        stub_request(:post, 'https://api.example.com/v1/chat')
          .to_return(status: 200, body: { choices: [{ message: { content: 'hello' } }] }.to_json,
                     headers: { 'Content-Type' => 'application/json' })

        client = @client_class.new(system_prompt: 'test', messages: [{ role: 'user', content: 'hi' }], api_key: 'key')
        result = client.call

        assert result[:success]
        assert_equal 'hello', result[:response][:message]['content']
      end

      def test_call_handles_api_failure
        stub_request(:post, 'https://api.example.com/v1/chat')
          .to_return(status: 400, body: 'Bad Request')

        client = @client_class.new(system_prompt: 'test', messages: [], api_key: 'key')
        result = client.call

        refute result[:success]
        assert_match(/API Request failed/, result[:response][:error][:message])
      end

      def test_call_returns_the_provider_error_and_usage_from_a_200_reply
        stub_request(:post, 'https://api.example.com/v1/chat')
          .to_return(status: 200, body: { error: { message: 'Quota exceeded' }, usage: { total_tokens: 7 } }.to_json,
                     headers: { 'Content-Type' => 'application/json' })

        client = @client_class.new(system_prompt: 'test', messages: [], api_key: 'key')
        result = client.call

        refute result[:success]
        assert_equal 'API Error: Quota exceeded', result[:response][:error][:message]
        assert_equal({ 'total_tokens' => 7 }, result[:usage])
      end

      def test_call_handles_missing_message_in_response
        stub_request(:post, 'https://api.example.com/v1/chat')
          .to_return(status: 200, body: { choices: [] }.to_json,
                     headers: { 'Content-Type' => 'application/json' })

        client = @client_class.new(system_prompt: 'test', messages: [], api_key: 'key')
        result = client.call

        refute result[:success]
        assert_match(/missing message content/i, result[:response][:error][:message])
      end

      def test_reuses_memoized_connection_across_requests
        stub_request(:post, 'https://api.example.com/v1/chat')
          .to_return(status: 200, body: { choices: [{ message: { content: 'ok' } }] }.to_json,
                     headers: { 'Content-Type' => 'application/json' })

        connection = RequestBuilder.build_connection('https://api.example.com')
        RequestBuilder.expects(:build_connection).once.returns(connection)

        client = @client_class.new(system_prompt: 'test', messages: [{ role: 'user', content: 'hi' }], api_key: 'key')

        3.times { client.send(:execute_request) }
      end

      def test_reuses_memoized_connection_across_retries
        RetryHandler.any_instance.stubs(:wait)
        stub_request(:post, 'https://api.example.com/v1/chat')
          .to_return(status: 200, body: { choices: [{ message: { content: 'ok' } }] }.to_json,
                     headers: { 'Content-Type' => 'application/json' })

        connection = RequestBuilder.build_connection('https://api.example.com')
        success = RequestBuilder.execute(connection, '/v1/chat',
                                         headers: { 'Content-Type' => 'application/json' },
                                         body: { model: 'test-model' })

        RequestBuilder.expects(:build_connection).once.returns(connection)
        error = Faraday::ServerError.new('unavailable', status: 503)
        RequestBuilder.stubs(:execute).raises(error).then.raises(error).then.returns(success)

        client = @client_class.new(system_prompt: 'test', messages: [], api_key: 'key')
        result = client.call

        assert result[:success]
        assert_equal 'ok', result[:response][:message]['content']
      end
    end
  end
end
