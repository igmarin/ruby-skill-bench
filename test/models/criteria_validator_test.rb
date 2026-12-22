# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Models
    class CriteriaValidatorTest < Minitest::Test
      def test_accepts_any_integer_minimum_delta
        [-10, 0, 10].each do |delta|
          assert validate(delta)[:success], "minimum_delta #{delta} should be valid"
        end
      end

      def test_rejects_non_integer_minimum_delta
        [-10.5, '-10'].each do |delta|
          result = validate(delta)

          refute result[:success], "minimum_delta #{delta.inspect} should be invalid"
          assert_equal 'Minimum delta must be an integer', result[:response][:error][:message]
        end
      end

      private

      def validate(minimum_delta)
        Dir.mktmpdir do |dir|
          path = File.join(dir, 'criteria.json')
          File.write(path, {
            dimensions: [{ name: 'correctness', max_score: 100 }],
            pass_threshold: 70,
            minimum_delta: minimum_delta
          }.to_json)
          CriteriaValidator.call(path: path)
        end
      end
    end
  end
end
