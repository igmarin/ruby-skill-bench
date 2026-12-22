# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Services
    class CostCalculatorTest < Minitest::Test
      def test_computes_cost_for_known_model
        usage = { prompt_tokens: 1000, completion_tokens: 2000, total_tokens: 3000 }

        cost = CostCalculator.call(usage: usage, model: 'gpt-4o')

        # 1K input * $0.0025 + 2K output * $0.010 = 0.0025 + 0.020
        assert_in_delta 0.0225, cost, 1e-6
      end

      def test_computes_cost_for_anthropic_model
        usage = { prompt_tokens: 1000, completion_tokens: 1000, total_tokens: 2000 }

        cost = CostCalculator.call(usage: usage, model: 'claude-3-5-sonnet')

        # 1K input * $0.003 + 1K output * $0.015 = 0.018
        assert_in_delta 0.018, cost, 1e-6
      end

      def test_matches_dated_model_variant_by_prefix
        usage = { prompt_tokens: 1000, completion_tokens: 0, total_tokens: 1000 }

        cost = CostCalculator.call(usage: usage, model: 'claude-3-5-sonnet-20241022')

        assert_in_delta 0.003, cost, 1e-6
      end

      def test_prices_claude_4_default_models
        usage = { prompt_tokens: 1000, completion_tokens: 1000, total_tokens: 2000 }

        # Defaults the codebase actually passes in (config/defaults.rb,
        # clients/provider_schemas.rb) must resolve, not fall through to nil.
        sonnet_cost = CostCalculator.call(usage: usage, model: 'claude-sonnet-4-20250514')
        opus_cost = CostCalculator.call(usage: usage, model: 'claude-opus-4-7')

        # claude-sonnet-4: 1K * $0.003 + 1K * $0.015 = 0.018
        assert_in_delta 0.018, sonnet_cost, 1e-6
        # claude-opus-4-7: 1K * $0.005 + 1K * $0.025 = 0.030
        assert_in_delta 0.030, opus_cost, 1e-6
      end

      def test_newer_opus_models_do_not_inherit_the_opus_4_price
        usage = { prompt_tokens: 1000, completion_tokens: 1000, total_tokens: 2000 }

        { 'claude-opus-4-5-20251101' => 0.030, 'claude-opus-4-6' => 0.030, 'claude-opus-4-8' => 0.030,
          'claude-opus-5-5' => 0.024, 'claude-opus-5-6' => 0.024 }.each do |model, cost|
          assert_in_delta cost, CostCalculator.call(usage: usage, model: model), 1e-6, model
        end
      end

      def test_opus_4_and_4_1_keep_the_opus_4_price
        usage = { prompt_tokens: 1000, completion_tokens: 1000, total_tokens: 2000 }

        %w[claude-opus-4-20250514 claude-opus-4-1-20250805].each do |model|
          assert_in_delta 0.090, CostCalculator.call(usage: usage, model: model), 1e-6, model
        end
      end

      def test_prices_default_anthropic_model
        usage = { prompt_tokens: 1000, completion_tokens: 1000, total_tokens: 2000 }

        # claude-sonnet-5-6: 1K * $0.002 + 1K * $0.010 = 0.012
        assert_in_delta 0.012, CostCalculator.call(usage: usage, model: 'claude-sonnet-5-6'), 1e-6
      end

      def test_prefers_longest_matching_prefix
        usage = { prompt_tokens: 1000, completion_tokens: 0, total_tokens: 1000 }

        cost = CostCalculator.call(usage: usage, model: 'gpt-4o-mini-2024-07-18')

        # Must resolve to gpt-4o-mini ($0.00015), not gpt-4o ($0.0025).
        assert_in_delta 0.00015, cost, 1e-8
      end

      def test_prefix_matches_only_a_whole_name_or_a_name_followed_by_a_dash
        usage = { prompt_tokens: 1000, completion_tokens: 1000, total_tokens: 2000 }

        %w[gpt-4.5-preview gpt-4.10 gpt-4ox gpt-5 claude-opus-50].each do |model|
          assert_nil CostCalculator.call(usage: usage, model: model), model
        end
        assert_in_delta 0.09, CostCalculator.call(usage: usage, model: 'gpt-4-0613'), 1e-6
      end

      def test_other_variants_of_a_model_have_no_price
        usage = { prompt_tokens: 1000, completion_tokens: 1000, total_tokens: 2000 }

        %w[gpt-5.1-codex-mini gpt-4o-audio-preview gpt-4-32k gpt-6-luna-pro gpt-4.1-nano-x].each do |model|
          assert_nil CostCalculator.call(usage: usage, model: model), model
        end
      end

      def test_latest_alias_has_the_price_of_its_model
        usage = { prompt_tokens: 1000, completion_tokens: 0, total_tokens: 1000 }

        assert_in_delta 0.003, CostCalculator.call(usage: usage, model: 'claude-3-5-sonnet-latest'), 1e-6
      end

      def test_prices_current_models
        usage = { prompt_tokens: 1_000_000, completion_tokens: 1_000_000, total_tokens: 2_000_000 }

        { 'gpt-4.1' => 10, 'gpt-4.1-mini-2025-04-14' => 2, 'gpt-4.1-nano-2025-04-14' => 0.5, 'gpt-5.4-mini' => 5.25, 'gpt-5.5-pro' => 210, 'gpt-6-luna' => 0.6,
          'gpt-6.2-sol' => 12, 'gpt-6.3-astra' => 48, 'claude-haiku-4-5-20251001' => 6, 'claude-haiku-5-5' => 0.6,
          'claude-sonnet-4-6' => 18, 'claude-sonnet-5' => 12, 'claude-opus-5' => 30, 'claude-fable-5-1' => 60,
          'claude-fable-5-2' => 48 }.each do |model, cost|
          assert_in_delta cost, CostCalculator.call(usage: usage, model: model), 1e-6, model
        end
      end

      def test_returns_nil_for_unknown_model
        usage = { prompt_tokens: 1000, completion_tokens: 1000, total_tokens: 2000 }

        assert_nil CostCalculator.call(usage: usage, model: 'mock')
      end

      def test_returns_nil_for_nil_model
        assert_nil CostCalculator.call(usage: { prompt_tokens: 10 }, model: nil)
      end

      def test_handles_empty_usage_as_zero
        cost = CostCalculator.call(usage: {}, model: 'gpt-4o')

        assert_in_delta 0.0, cost, 1e-9
      end

      def test_handles_nil_usage_without_crashing
        cost = CostCalculator.call(usage: nil, model: 'gpt-4o')

        assert_in_delta 0.0, cost, 1e-9
      end

      def test_tolerates_string_usage_keys
        usage = { 'prompt_tokens' => 1000, 'completion_tokens' => 0 }

        cost = CostCalculator.call(usage: usage, model: 'gpt-4o')

        assert_in_delta 0.0025, cost, 1e-6
      end
    end
  end
end
