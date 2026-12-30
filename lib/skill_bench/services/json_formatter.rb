# frozen_string_literal: true

require 'json'
require_relative '../version'

module SkillBench
  module Services
    # Formats evaluation results as JSON.
    class JsonFormatter
      # Zeroed token usage used when a result carries no usage data.
      EMPTY_USAGE = { prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 }.freeze

      # Version of the JSON reports of `run` and `run --all`. It is separate from the version
      # of the trend entries, so a change to the reports does not restart the trends.
      SCHEMA_VERSION = 1

      # Format result as JSON.
      #
      # Ensures the top-level :tokens, :cost, :model, :gem_version and :schema_version
      # fields are always present (additive; existing keys are preserved) so JSON
      # consumers see a stable shape.
      #
      # @param result [Hash] Eval result.
      # @return [String] JSON-formatted string.
      def self.format(result)
        JSON.pretty_generate(with_run_fields(result))
      end

      # Returns the result augmented with the token, cost, model and version fields.
      #
      # @param result [Hash] Eval result (returned unchanged when not a Hash).
      # @return [Hash] Result with those fields guaranteed present.
      def self.with_run_fields(result)
        return result unless result.is_a?(Hash)

        tokens = result[:tokens] || result.dig(:response, :tokens) || EMPTY_USAGE
        cost = result.key?(:cost) ? result[:cost] : result.dig(:response, :cost)
        result.merge(tokens: tokens, cost: cost, model: result[:model], gem_version: VERSION, schema_version: SCHEMA_VERSION)
      end
    end
  end
end
