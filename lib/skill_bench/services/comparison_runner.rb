# frozen_string_literal: true

require_relative 'variant_resolver'
require_relative 'runner_service'
require_relative 'trend_recorder_service'

module SkillBench
  module Services
    # Runs both variants of a skill comparison.
    class ComparisonRunner
      # Runs both variants and returns their results.
      #
      # @param variant_a [Hash] First variant specification
      # @param variant_b [Hash] Second variant specification
      # @param skill_name [String] Name of the skill to compare
      # @param eval_path [String] Path to the eval directory
      # @param manifest_path [String, nil] Optional path to registry manifest
      # @return [Hash] Hash with :result_a and :result_b keys
      def self.call(variant_a, variant_b, skill_name, eval_path, manifest_path: nil)
        new(variant_a, variant_b, skill_name, eval_path, manifest_path: manifest_path).call
      end

      # @param variant_a [Hash] First variant specification
      # @param variant_b [Hash] Second variant specification
      # @param skill_name [String] Name of the skill to compare
      # @param eval_path [String] Path to the eval directory
      # @param manifest_path [String, nil] Optional path to registry manifest
      def initialize(variant_a, variant_b, skill_name, eval_path, manifest_path: nil)
        @variant_a = variant_a
        @variant_b = variant_b
        @skill_name = skill_name
        @eval_path = eval_path
        @manifest_path = manifest_path
      end

      # Runs both variants and returns their results.
      #
      # @return [Hash] Hash with :result_a and :result_b keys
      def call
        skill_paths_a = VariantResolver.call(@variant_a, @skill_name, manifest_path: @manifest_path)
        skill_paths_b = VariantResolver.call(@variant_b, @skill_name, manifest_path: @manifest_path)

        result_a = run_variant(@variant_a, skill_paths_a)
        result_b = run_variant(@variant_b, skill_paths_b)

        { result_a: result_a, result_b: result_b }
      end

      private

      # Runs the eval with one variant.
      #
      # A pack skill is resolved through its pack, as `run --pack` does, because it
      # lives outside the project. A path from the user goes through the path check.
      #
      # @param variant [Hash] Variant specification
      # @param skill_paths [Array<String>] Resolved skill paths of the variant
      # @return [Hash] {RunnerService} result
      def run_variant(variant, skill_paths)
        return RunnerService.call(eval_name: @eval_path, skill_names: skill_paths) unless variant[:type] == :pack

        RunnerService.new(
          eval_name: @eval_path, skill_names: [@skill_name], pack: variant[:name], registry_manifest: @manifest_path,
          # Recorded by path: both packs have the same skill name and must not share a history.
          trend_recorder: ->(result, eval_name, _skill_names) { TrendRecorderService.call(result, eval_name, skill_paths) }
        ).call
      end
    end
  end
end
