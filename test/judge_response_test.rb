# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class JudgeResponseTest < Minitest::Test
    def test_parses_valid_judge_json
      result = Judge::Response.call(json: valid_judge_json)

      assert result[:success]
      response = result[:response][:judge_response]

      assert_equal 5, response.dimensions.size
      assert_equal 28, response.dimensions['correctness'][:score]
      assert_equal 30, response.dimensions['correctness'][:max_score]
      assert_equal 'Good work', response.dimensions['correctness'][:reasoning]
      assert_equal 'Overall solid', response.overall_reasoning
    end

    def test_rejects_invalid_json
      result = Judge::Response.call(json: 'not json')

      refute result[:success]
      assert_match(/Invalid JSON/, result[:response][:error][:message])
    end

    def test_rejects_missing_dimensions_key
      result = Judge::Response.call(json: { overall_reasoning: 'ok' }.to_json)

      refute result[:success]
      assert_match(/missing 'dimensions'/, result[:response][:error][:message])
    end

    def test_rejects_empty_dimensions
      result = Judge::Response.call(json: { dimensions: {}, overall_reasoning: 'ok' }.to_json)

      refute result[:success]
      assert_match(/empty/, result[:response][:error][:message])
    end

    def test_rejects_dimension_without_score
      result = Judge::Response.call(json: invalid_dimension_json)

      refute result[:success]
      assert_match(/missing score/, result[:response][:error][:message])
    end

    def test_accepts_integer_and_float_scores
      result = Judge::Response.call(json: mixed_scores_json)

      assert result[:success]
      response = result[:response][:judge_response]

      assert_equal 28, response.dimensions['correctness'][:score]
      assert_in_delta(22.5, response.dimensions['skill_adherence'][:score])
    end

    def test_rejects_non_numeric_score
      result = Judge::Response.call(json: non_numeric_score_json)

      refute result[:success]
      assert_match(/invalid score/, result[:response][:error][:message])
      assert_match(/correctness/, result[:response][:error][:message])
    end

    def test_rejects_score_out_of_bounds
      result = Judge::Response.call(json: out_of_bounds_score_json)

      refute result[:success]
      assert_match(/out of bounds/, result[:response][:error][:message])
      assert_match(/correctness/, result[:response][:error][:message])
    end

    def test_rejects_negative_score
      result = Judge::Response.call(json: negative_score_json)

      refute result[:success]
      assert_match(/out of bounds/, result[:response][:error][:message])
      assert_match(/correctness/, result[:response][:error][:message])
    end

    def test_parses_markdown_fenced_json
      result = Judge::Response.call(json: "```json\n#{valid_judge_json}\n```")

      assert result[:success]
      response = result[:response][:judge_response]

      assert_equal 28, response.dimensions['correctness'][:score]
    end

    def test_parses_plain_markdown_fenced_json
      result = Judge::Response.call(json: "```\n#{valid_judge_json}\n```")

      assert result[:success]
      response = result[:response][:judge_response]

      assert_equal 28, response.dimensions['correctness'][:score]
    end

    def test_parses_json_after_reasoning_text
      result = Judge::Response.call(json: "The `{ name: }` hash is fine, so 28/30.\n\n#{valid_judge_json}\n")

      assert result[:success]
      assert_equal 28, result[:response][:judge_response].dimensions['correctness'][:score]
    end

    def test_parses_fenced_json_after_reasoning_text
      result = Judge::Response.call(json: "Scoring each dimension.\n\n```json\n#{valid_judge_json}\n```\n")

      assert result[:success]
      assert_equal 28, result[:response][:judge_response].dimensions['correctness'][:score]
    end

    def test_uses_the_final_json_not_json_quoted_from_the_agent_output
      quoted = { dimensions: { correctness: { score: 30, max_score: 30 } } }.to_json
      result = Judge::Response.call(json: "The agent wrote #{quoted}, which I ignore.\n#{valid_judge_json}")

      assert result[:success]
      assert_equal 28, result[:response][:judge_response].dimensions['correctness'][:score]
    end

    def test_rejects_quoted_json_when_the_reply_does_not_end_with_json
      result = Judge::Response.call(json: "The agent wrote #{valid_judge_json}, but I cannot score it.")

      refute result[:success]
      assert_match(/Invalid JSON/, result[:response][:error][:message])
    end

    def test_invalid_json_error_shows_how_the_reply_ended
      result = Judge::Response.call(json: "#{valid_judge_json}\nI also checked the diff.")

      assert_match(/reply ends with .*I also checked the diff\./m, result[:response][:error][:message])
    end

    def test_errors_that_quote_the_reply_carry_a_safe_summary
      replies = [
        'SECRET',
        { dimensions: { SECRET: {} } }.to_json,
        { dimensions: { correctness: { score: 'SECRET' } } }.to_json,
        { dimensions: { correctness: { score: 1, max_score: 'SECRET' } } }.to_json,
        { dimensions: { SECRET: { score: 9, max_score: 1 } } }.to_json
      ]

      replies.each do |reply|
        error = Judge::Response.call(json: reply)[:response][:error]

        assert_includes error[:message], 'SECRET'
        assert_equal Judge::Response::REPLY_ERROR_SUMMARY, error[:summary]
      end
    end

    def test_accepts_json_between_prompt_style_markers
      result = Judge::Response.call(json: "<<JUDGE_OUTPUT>>\n#{valid_judge_json}\n<<END_JUDGE_OUTPUT>>")

      assert result[:success]
    end

    def test_rejects_cut_off_json
      result = Judge::Response.call(json: "Scoring.\n#{valid_judge_json[0..-20]}")

      refute result[:success]
      assert_match(/Invalid JSON/, result[:response][:error][:message])
    end

    private

    def valid_judge_json
      {
        dimensions: {
          correctness: { score: 28, max_score: 30, reasoning: 'Good work' },
          skill_adherence: { score: 22, max_score: 25, reasoning: 'Followed well' },
          code_quality: { score: 16, max_score: 20, reasoning: 'Clean code' },
          test_coverage: { score: 13, max_score: 15, reasoning: 'Good tests' },
          documentation: { score: 8, max_score: 10, reasoning: 'Adequate docs' }
        },
        overall_reasoning: 'Overall solid'
      }.to_json
    end

    def invalid_dimension_json
      {
        dimensions: {
          correctness: { max_score: 30, reasoning: 'Missing score' }
        },
        overall_reasoning: 'Bad'
      }.to_json
    end

    def mixed_scores_json
      {
        dimensions: {
          correctness: { score: 28, max_score: 30, reasoning: 'Good' },
          skill_adherence: { score: 22.5, max_score: 25, reasoning: 'Followed' }
        },
        overall_reasoning: 'Mixed'
      }.to_json
    end

    def non_numeric_score_json
      {
        dimensions: {
          correctness: { score: 'abc', max_score: 30, reasoning: 'Bad' }
        },
        overall_reasoning: 'Invalid'
      }.to_json
    end

    def out_of_bounds_score_json
      {
        dimensions: {
          correctness: { score: 35, max_score: 30, reasoning: 'Too high' }
        },
        overall_reasoning: 'Out of bounds'
      }.to_json
    end

    def negative_score_json
      {
        dimensions: {
          correctness: { score: -5, max_score: 30, reasoning: 'Too low' }
        },
        overall_reasoning: 'Negative score'
      }.to_json
    end
  end
end
