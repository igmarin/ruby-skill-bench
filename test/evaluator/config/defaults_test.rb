# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class Config
    class DefaultsTest < Minitest::Test
      def test_call_returns_success
        result = Defaults.call

        assert result[:success]
        assert_kind_of Hash, result[:response][:config]
      end

      def test_config_returns_hash_with_required_keys
        config = Defaults.config

        assert_kind_of Symbol, config[:current_llm_provider]
        assert_kind_of Integer, config[:max_execution_time]
        assert_includes [Array, NilClass], config[:allowed_commands].class
        assert_kind_of Hash, config[:llm_providers_config]
      end

      def test_config_has_openai_provider
        config = Defaults.config

        assert config[:llm_providers_config].key?(:openai)
        assert_equal 'gpt-6-luna', config[:llm_providers_config][:openai][:model]
      end

      def test_config_has_gemini_provider
        config = Defaults.config

        assert config[:llm_providers_config].key?(:gemini)
        gemini = config[:llm_providers_config][:gemini]

        assert_equal 'gemini-3.8-flash', gemini[:model]
        assert_equal 'global', gemini[:location]
      end

      def test_defaults_match_the_provider_schemas
        Defaults.config[:llm_providers_config].each do |provider, settings|
          assert_equal Clients::ProviderSchemas.for(provider), settings, provider
        end
      end

      # Each of these was shut down by its provider.
      def test_no_default_model_is_retired
        retired = %w[gemini-1.5-flash-latest llama-3.3-70b-versatile deepseek-chat anthropic/claude-3.5-sonnet]
        defaults = Clients::ProviderSchemas.names.map { |name| Clients::ProviderSchemas.for(name)[:model] }

        assert_empty defaults & retired
      end

      def test_default_provider_is_openai
        config = Defaults.config

        assert_equal :openai, config[:current_llm_provider]
      end

      def test_default_max_execution_time_value
        config = Defaults.config

        assert_equal 30, config[:max_execution_time]
      end

      def test_default_allowed_commands_is_nil
        config = Defaults.config

        assert_nil config[:allowed_commands]
      end

      def test_default_allow_host_execution_is_false
        config = Defaults.config

        assert_includes config, :allow_host_execution
        refute config[:allow_host_execution]
      end
    end
  end
end
