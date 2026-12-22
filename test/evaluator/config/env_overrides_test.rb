# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class Config
    class EnvOverridesTest < Minitest::Test
      def test_returns_nested_provider_overrides_for_present_env_values
        result = EnvOverrides.call(
          env: {
            'OPENAI_API_KEY' => 'openai-key',
            'GEMINI_API_KEY' => 'gemini-key',
            'GEMINI_LOCATION' => 'us-east1',
            'GEMINI_PROJECT_ID' => 'gemini-project'
          }
        )

        assert result[:success]
        assert_equal(
          {
            openai: { api_key: 'openai-key' },
            gemini: {
              api_key: 'gemini-key',
              location: 'us-east1',
              project_id: 'gemini-project'
            }
          },
          result[:response][:overrides]
        )
      end

      def test_omits_absent_env_values
        result = EnvOverrides.call(env: {})

        assert result[:success]
        assert_equal({}, result[:response][:overrides])
      end

      def test_maps_bedrock_bearer_token_and_region
        result = EnvOverrides.call(
          env: {
            'AWS_BEARER_TOKEN_BEDROCK' => 'bedrock-token',
            'SKILL_BENCH_BEDROCK_REGION' => 'eu-west-1',
            'SKILL_BENCH_BEDROCK_MODEL' => 'amazon.nova-lite-v1:0'
          }
        )

        assert result[:success]
        assert_equal(
          { bedrock: { api_key: 'bedrock-token', location: 'eu-west-1', model: 'amazon.nova-lite-v1:0' } },
          result[:response][:overrides]
        )
      end

      def test_prefixed_name_wins_over_the_name_without_a_prefix
        result = EnvOverrides.call(
          env: {
            'SKILL_BENCH_XAI_API_KEY' => 'prefixed-key',
            'XAI_API_KEY' => 'native-key',
            'SKILL_BENCH_XAI_MODEL' => 'grok-4'
          }
        )

        assert result[:success]
        assert_equal(
          { xai: { api_key: 'prefixed-key', model: 'grok-4' } },
          result[:response][:overrides]
        )
      end

      def test_ignores_blank_env_values
        result = EnvOverrides.call(
          env: { 'SKILL_BENCH_XAI_API_KEY' => '', 'XAI_API_KEY' => 'native-key', 'OPENAI_API_KEY' => ' ' }
        )

        assert_equal({ xai: { api_key: 'native-key' } }, result[:response][:overrides])
      end

      def test_resolve_order_for_azure
        env = {
          'SKILL_BENCH_AZURE_API_KEY' => '1', 'SKILL_BENCH_AZURE_OPENAI_API_KEY' => '2', 'AZURE_API_KEY' => '3',
          'AZURE_OPENAI_API_KEY' => '5'
        }

        assert_equal %w[1 2 3 file 5], resolved_in_turn(env, :azure, :api_key)
      end

      def test_resolve_order_for_the_bedrock_region
        env = {
          'SKILL_BENCH_BEDROCK_LOCATION' => '1', 'SKILL_BENCH_BEDROCK_REGION' => '2', 'BEDROCK_LOCATION' => '3',
          'AWS_REGION' => '5'
        }

        assert_equal %w[1 2 3 file 5], resolved_in_turn(env, :bedrock, :location)
      end

      def test_resolve_returns_the_configured_value_when_no_variable_is_set
        assert_nil EnvOverrides.resolve(provider: 'mistral', setting: :api_key, configured: nil, env: {})
        assert_equal '', EnvOverrides.resolve(provider: 'mistral', setting: :api_key, configured: '', env: {})
      end

      private

      # Resolves again and again, each time without the source that won before.
      def resolved_in_turn(env, provider, setting)
        env = env.dup
        configured = 'file'
        Array.new(env.size + 1) do
          EnvOverrides.resolve(provider:, setting:, configured:, env:).tap do |value|
            value == 'file' ? configured = nil : env.delete(env.key(value))
          end
        end
      end
    end
  end
end
