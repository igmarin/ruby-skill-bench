# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class SkillAdherenceEvalTest < Minitest::Test
    EVALS_DIR = File.expand_path('../../evals/skills', __dir__)

    # The judge never sees the skill, so the default text gives it nothing to check.
    def test_evals_with_fixtures_describe_skill_adherence
      default = DEFAULT_DIMENSIONS.find { |dimension| dimension.name == 'skill_adherence' }.description

      %w[create-service-object refactor-process triage-bug write-yard-docs].each do |name|
        criteria = Models::Eval.load(File.join(EVALS_DIR, name, 'basic')).criteria
        description = criteria.dimensions.find { |dimension| dimension.name == 'skill_adherence' }.description

        refute_equal default, description, "#{name} keeps the default skill_adherence text"
      end
    end
  end
end
