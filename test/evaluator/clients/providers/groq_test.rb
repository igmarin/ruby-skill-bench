# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Clients
    module Providers
      class GroqTest < Minitest::Test
        def setup
          Config.reset
          Config.current_llm_provider = :groq
        end

        def test_call_returns_message_content_on_success
          Config.setup do |config|
            config.set_provider_api_key(:groq, 'test_groq_key')
          end

          stub_request(:post, %r{api\.groq\.com.*chat/completions})
            .to_return(
              status: 200,
              body: { choices: [{ message: { content: 'Hello from Groq', role: 'assistant' } }] }.to_json,
              headers: { 'Content-Type' => 'application/json' }
            )

          old_stderr = $stderr
          $stderr = StringIO.new
          result = Groq.call(
            api_key: 'test_groq_key',
            model: 'llama-3.1',
            system_prompt: 'System',
            messages: [{ role: 'user', content: 'Hi' }]
          )
          $stderr = old_stderr

          assert result[:success]
          assert_equal 'Hello from Groq', result[:response][:message]['content']
        end

        def test_call_returns_error_on_api_failure
          Config.setup do |config|
            config.set_provider_api_key(:groq, 'test_groq_key')
          end

          stub_request(:post, %r{api\.groq\.com.*chat/completions})
            .to_return(status: 401, body: 'Unauthorized')

          old_stderr = $stderr
          $stderr = StringIO.new
          result = Groq.call(
            api_key: 'test_groq_key',
            model: 'llama-3.1',
            system_prompt: 'System',
            messages: [{ role: 'user', content: 'Hi' }]
          )
          $stderr = old_stderr

          refute result[:success]
        end

        def test_default_request_goes_to_the_openai_compatible_path
          assert_requested_url 'https://api.groq.com/openai/v1/chat/completions'
          assert_requested_url 'https://api.groq.com/openai/v1/chat/completions', base_url: 'https://api.groq.com/openai/v1'
        end

        def test_own_gateway_and_request_path_keep_their_url
          assert_requested_url 'https://gateway.example.com/chat/completions', base_url: 'https://gateway.example.com'
          assert_requested_url 'https://api.groq.com.example.com/chat/completions', base_url: 'https://api.groq.com.example.com'
          assert_requested_url 'https://api.groq.com/other', request_path: '/other'
        end

        def test_request_path_without_a_leading_slash_extends_the_default_base_url
          assert_requested_url 'https://api.groq.com/openai/v1/chat/completions', request_path: 'chat/completions'
        end

        def test_provider_name
          client = Groq.new(system_prompt: '', messages: [])

          assert_equal :groq, client.provider_name
        end

        private

        def assert_requested_url(url, **)
          request = stub_request(:post, url).to_return(
            status: 200,
            body: { choices: [{ message: { content: 'Hi', role: 'assistant' } }] }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )

          Groq.call(api_key: 'test_groq_key', model: 'm', system_prompt: '', messages: [], **)

          assert_requested request
          WebMock.reset!
        end
      end
    end
  end
end
