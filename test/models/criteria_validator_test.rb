# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Models
    class CriteriaValidatorTest < Minitest::Test
      def test_accepts_any_integer_minimum_delta
        [-10, 0, 10].each do |delta|
          assert validate(minimum_delta: delta)[:success], "minimum_delta #{delta} should be valid"
        end
      end

      def test_rejects_non_integer_minimum_delta
        [-10.5, '-10'].each do |delta|
          result = validate(minimum_delta: delta)

          refute result[:success], "minimum_delta #{delta.inspect} should be invalid"
          assert_equal 'Minimum delta must be an integer', result[:response][:error][:message]
        end
      end

      def test_rejects_missing_fields
        %i[pass_threshold minimum_delta].each do |field|
          result = validate(field => nil)

          refute result[:success], "missing #{field} should be invalid"
          assert_equal "Missing required fields: #{field}", result[:response][:error][:message]
        end
      end

      def test_accepts_a_pass_threshold_inside_the_range
        [0, 100].each do |threshold|
          assert validate(pass_threshold: threshold)[:success], "pass_threshold #{threshold} should be valid"
        end
      end

      def test_rejects_a_pass_threshold_outside_the_range
        [101, -1, '70'].each do |threshold|
          result = validate(pass_threshold: threshold)

          refute result[:success], "pass_threshold #{threshold.inspect} should be invalid"
          assert_equal 'Pass threshold must be between 0 and 100', result[:response][:error][:message]
        end
      end

      private

      def validate(overrides)
        criteria = { dimensions: [{ name: 'correctness', max_score: 100 }], pass_threshold: 70, minimum_delta: 10 }
        Dir.mktmpdir do |dir|
          path = File.join(dir, 'criteria.json')
          File.write(path, criteria.merge(overrides).compact.to_json)
          CriteriaValidator.call(path: path)
        end
      end
    end
  end
end
