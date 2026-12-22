# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Services
    class ComparisonRunnerTest < Minitest::Test
      def setup
        @variant_a = { type: :path, path: '/path/to/skill-a' }
        @variant_b = { type: :path, path: '/path/to/skill-b' }
        @skill_name = 'test-skill'
        @eval_path = 'evals/test'
      end

      def test_call_runs_each_variant_with_its_own_skill
        RunnerService.stubs(:call).with(eval_name: @eval_path, skill_names: ['/path/to/skill-a']).returns(:a)
        RunnerService.stubs(:call).with(eval_name: @eval_path, skill_names: ['/path/to/skill-b']).returns(:b)

        result = ComparisonRunner.call(@variant_a, @variant_b, @skill_name, @eval_path)

        assert_equal({ result_a: :a, result_b: :b }, result)
      end

      def test_call_passes_eval_path_to_runner
        Services::VariantResolver.stubs(:call).returns(['/path/to/skill']).twice
        Services::RunnerService.stubs(:call).with do |kwargs|
          kwargs[:eval_name] == @eval_path
        end.returns(success: true, response: {}).twice

        ComparisonRunner.call(@variant_a, @variant_b, @skill_name, @eval_path)
      end
    end
  end
end
