# frozen_string_literal: true

module SkillBench
  module Services
    # Estimates the USD cost of an LLM run from token usage and a model name.
    #
    # Prices are approximate, drawn from public OpenAI/Anthropic pricing pages,
    # and expressed in USD per 1,000 tokens. Provider pricing changes over time,
    # so treat the result as a rough estimate and extend {PRICES} as needed.
    class CostCalculator
      # Approximate per-model prices in USD per 1,000 tokens.
      # Keyed by a canonical model name, which also covers the name followed by a
      # {VERSION_SUFFIX}; longer names win on lookup so that dated variants (e.g.
      # "claude-sonnet-4-20250514") resolve correctly. Another variant, such as
      # `-nano` or `-pro`, has its own price and needs its own entry.
      #
      # Some models charge more for a long prompt (over 100K tokens for Claude
      # Haiku 5.5, over 272K for most GPT models from 5.4 on). Usage is a sum over many
      # requests, so the lower price is used.
      #
      # Sources, read 2026-12-22: https://developers.openai.com/api/docs/pricing
      # (standard speed) and https://platform.claude.com/docs/en/about-claude/pricing.
      # Models no longer listed there keep their last known price.
      PRICES = {
        'gpt-6.3-astra' => { input: 0.008, output: 0.040 },
        'gpt-6.2-sol' => { input: 0.002, output: 0.010 },
        'gpt-6.2-astra' => { input: 0.008, output: 0.040 },
        'gpt-6.1-terra' => { input: 0.001, output: 0.005 },
        'gpt-6.1-sol' => { input: 0.002, output: 0.010 },
        'gpt-6-luna' => { input: 0.0001, output: 0.0005 },
        'gpt-6-astra' => { input: 0.010, output: 0.050 },
        'gpt-6-sol' => { input: 0.002, output: 0.010 },
        'gpt-5.6-sol' => { input: 0.005, output: 0.030 },
        'gpt-5.6-terra' => { input: 0.002, output: 0.012 },
        'gpt-5.6-luna' => { input: 0.0002, output: 0.0012 },
        'gpt-5.5' => { input: 0.005, output: 0.030 },
        'gpt-5.5-pro' => { input: 0.030, output: 0.180 },
        'gpt-5.4' => { input: 0.0025, output: 0.015 },
        'gpt-5.4-pro' => { input: 0.030, output: 0.180 },
        'gpt-5.4-mini' => { input: 0.00075, output: 0.0045 },
        'gpt-5.4-nano' => { input: 0.0002, output: 0.00125 },
        'gpt-5.2' => { input: 0.00175, output: 0.014 },
        'gpt-5.2-pro' => { input: 0.021, output: 0.168 },
        'gpt-5.1' => { input: 0.00125, output: 0.010 },
        'gpt-4.1' => { input: 0.002, output: 0.008 },
        'gpt-4.1-mini' => { input: 0.0004, output: 0.0016 },
        'gpt-4.1-nano' => { input: 0.0001, output: 0.0004 },
        'gpt-4o-mini' => { input: 0.00015, output: 0.0006 },
        'gpt-4o' => { input: 0.0025, output: 0.010 },
        'gpt-4-turbo' => { input: 0.01, output: 0.03 },
        'gpt-4' => { input: 0.03, output: 0.06 },
        'gpt-3.5-turbo' => { input: 0.0005, output: 0.0015 },
        'claude-fable-5' => { input: 0.010, output: 0.050 },
        'claude-fable-5-2' => { input: 0.008, output: 0.040 },
        'claude-mythos-5' => { input: 0.010, output: 0.050 },
        'claude-mythos-5-2' => { input: 0.008, output: 0.040 },
        'claude-opus-4' => { input: 0.015, output: 0.075 },
        'claude-opus-4-5' => { input: 0.005, output: 0.025 },
        'claude-opus-4-6' => { input: 0.005, output: 0.025 },
        'claude-opus-4-7' => { input: 0.005, output: 0.025 },
        'claude-opus-4-8' => { input: 0.005, output: 0.025 },
        'claude-opus-5' => { input: 0.005, output: 0.025 },
        'claude-opus-5-5' => { input: 0.004, output: 0.020 },
        'claude-opus-5-6' => { input: 0.004, output: 0.020 },
        'claude-sonnet-4' => { input: 0.003, output: 0.015 },
        'claude-sonnet-5' => { input: 0.002, output: 0.010 },
        'claude-sonnet-5-5' => { input: 0.002, output: 0.010 },
        'claude-sonnet-5-6' => { input: 0.002, output: 0.010 },
        'claude-haiku-4-5' => { input: 0.001, output: 0.005 },
        'claude-haiku-5-5' => { input: 0.0001, output: 0.0005 },
        'claude-3-5-sonnet' => { input: 0.003, output: 0.015 },
        'claude-3-5-haiku' => { input: 0.0008, output: 0.004 },
        'claude-3-opus' => { input: 0.015, output: 0.075 },
        'claude-3-sonnet' => { input: 0.003, output: 0.015 },
        'claude-3-haiku' => { input: 0.00025, output: 0.00125 }
      }.freeze

      # What may follow a name in {PRICES}: version numbers, a date or `-latest`.
      VERSION_SUFFIX = /\A(-\d+)+\z|\A-latest\z/

      # Token count that one priced unit of {PRICES} covers.
      TOKENS_PER_UNIT = 1000.0

      # Estimates the USD cost for a run.
      #
      # @param usage [Hash, nil] Token usage with :prompt_tokens and :completion_tokens.
      # @param model [String, nil] The model name (e.g. "gpt-4o").
      # @return [Float, nil] Estimated cost in USD, or nil when the model is unknown.
      def self.call(usage:, model:)
        new(usage, model).call
      end

      # @param usage [Hash, nil] Token usage hash.
      # @param model [String, nil] The model name.
      def initialize(usage, model)
        @usage = usage || {}
        @model = model
      end

      # Estimates the USD cost for the configured usage and model.
      #
      # @return [Float, nil] Estimated cost in USD, or nil when the model is unknown.
      def call
        price = price_for(@model)
        return nil unless price

        input_cost = units(:prompt_tokens) * price[:input]
        output_cost = units(:completion_tokens) * price[:output]
        (input_cost + output_cost).round(6)
      end

      private

      # Finds the price entry for a model by its name, or by the longest name followed by a {VERSION_SUFFIX}.
      #
      # @param model [String, nil] The model name.
      # @return [Hash, nil] Price entry with :input and :output, or nil when unknown.
      def price_for(model)
        key = model.to_s.downcase
        return PRICES[key] if PRICES.key?(key)

        PRICES.select { |name, _| key.start_with?(name) && key.delete_prefix(name).match?(VERSION_SUFFIX) }.max_by { |name, _| name.length }&.last
      end

      # Converts a usage token count into priced 1K-token units.
      #
      # @param key [Symbol] The usage key to read.
      # @return [Float] The number of priced units.
      def units(key)
        token_count(key) / TOKENS_PER_UNIT
      end

      # Reads a token count from the usage hash, tolerating string keys.
      #
      # @param key [Symbol] The usage key (e.g. :prompt_tokens).
      # @return [Integer] The token count, or zero when absent.
      def token_count(key)
        (@usage[key] || @usage[key.to_s] || 0).to_i
      end
    end
  end
end
