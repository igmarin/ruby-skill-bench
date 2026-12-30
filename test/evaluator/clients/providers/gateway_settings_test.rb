# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Clients
    # Every provider sends its requests to the configured `base_url` and `request_path`.
    class GatewaySettingsTest < Minitest::Test
      # The path each provider uses on its own, for a gateway that sets only `base_url`.
      DEFAULT_PATHS = {
        openai: '/v1/chat/completions',
        anthropic: '/v1/messages',
        gemini: '/v1/projects/my-project/locations/global/endpoints/openapi/chat/completions',
        ollama: '/v1/chat/completions',
        groq: '/chat/completions',
        deepseek: '/chat/completions',
        mistral: '/v1/chat/completions',
        opencode: '/v1/chat/completions',
        openrouter: '/api/v1/chat/completions',
        xai: '/v1/chat/completions',
        bedrock: '/openai/v1/chat/completions'
      }.freeze

      # Azure builds its address from `endpoint`, and its path from the model and `api_version`.
      EXCEPTIONS = %i[azure].freeze

      GATEWAY = 'https://gateway.example.com'

      def setup
        Config.reset
      end

      def teardown
        Config.reset
        super # webmock/minitest resets the recorded requests here
      end

      def test_every_provider_is_in_the_table
        assert_equal ProviderSchemas.names.sort, (DEFAULT_PATHS.keys + EXCEPTIONS).sort
      end

      def test_requests_go_to_the_configured_host
        DEFAULT_PATHS.each do |provider, path|
          assert_request_to("#{GATEWAY}#{path}", provider, base_url: GATEWAY)
        end
      end

      def test_requests_use_the_configured_path
        DEFAULT_PATHS.each_key do |provider|
          assert_request_to("#{GATEWAY}/custom/chat", provider, base_url: GATEWAY, request_path: '/custom/chat')
        end
      end

      def test_gemini_and_ollama_use_the_configured_path_on_their_own_host
        { gemini: 'https://aiplatform.googleapis.com', ollama: 'http://localhost:11434' }.each do |provider, host|
          assert_request_to("#{host}/custom/chat", provider, request_path: '/custom/chat')
        end
      end

      def test_gemini_and_ollama_keep_their_addresses_without_the_settings
        assert_request_to("https://aiplatform.googleapis.com#{DEFAULT_PATHS[:gemini]}", :gemini)
        assert_request_to(
          'https://us-central1-aiplatform.googleapis.com/v1/projects/my-project/locations/us-central1/endpoints/openapi/chat/completions',
          :gemini, location: 'us-central1'
        )
        assert_request_to('http://localhost:11434/v1/chat/completions', :ollama)
      end

      def test_blank_settings_count_as_unset
        ['', '  '].each do |blank|
          assert_request_to("https://aiplatform.googleapis.com#{DEFAULT_PATHS[:gemini]}", :gemini, base_url: blank, request_path: blank)
          assert_request_to('http://localhost:11434/v1/chat/completions', :ollama, base_url: blank, request_path: blank)
          assert_request_to('https://api.openai.com/v1/chat/completions', :openai, base_url: blank, request_path: blank)
        end
      end

      def test_gemini_refuses_to_send_a_key_over_http
        insecure = { api_key: 'key', base_url: 'http://gateway.example.com' }

        assert_raises(BaseUrlValidator::InvalidBaseURLError) { Providers::Gemini.new(insecure) }
        assert Providers::Gemini.new(insecure.merge(allow_insecure_base_url: true))
        assert Providers::Gemini.new(insecure.merge(base_url: 'http://localhost:8080'))
      end

      private

      def assert_request_to(url, provider, **settings)
        WebMock.reset!
        request = stub_request(:post, url).to_return(
          status: 200, body: { choices: [{ message: { content: 'Hi' } }], content: [{ type: 'text', text: 'Hi' }] }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )
        defaults = { api_key: 'key', model: 'model', location: 'global', project_id: 'my-project', system_prompt: '', messages: [] }

        ProviderRegistry.for(provider).call(**defaults, **settings)

        assert_requested request
      end
    end
  end
end
