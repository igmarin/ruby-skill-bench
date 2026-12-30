# frozen_string_literal: true

require_relative '../test_helper'

class JudgeTest < Minitest::Test
  def test_call_sends_prompt_to_client_and_returns_judge_response
    prompt = 'Evaluate this output'
    client_response = {
      success: true,
      response: { message: { 'content' => judge_json } }
    }

    SkillBench::Client.expects(:call).with do |params|
      params[:system_prompt].include?('objective judge') &&
        params[:messages].first[:content] == prompt
    end.returns(client_response)

    result = SkillBench::Judge::Judge.call(prompt: prompt)

    assert result[:success]
    response = result[:response][:judge_response]

    assert_equal 28, response.dimensions['correctness'][:score]
    assert_equal 'Overall solid', response.overall_reasoning
  end

  def test_call_returns_error_on_client_failure
    SkillBench::Client.expects(:call).returns({ success: false, response: { error: { message: 'API failure' } } })

    result = SkillBench::Judge::Judge.call(prompt: 'prompt')

    refute result[:success]
    assert_equal 'API failure', result[:response][:error][:message]
  end

  def test_system_prompt_treats_delimited_content_as_data_not_instructions
    system_prompt = SkillBench::Judge::Judge::SYSTEM_PROMPT

    assert_match(/objective judge/, system_prompt)
    assert_match(/data/i, system_prompt)
    assert_match(/never.*instruction/i, system_prompt)
    assert_match(/criteria/i, system_prompt)
    assert_match(/"Harness note:".*never attribute it to the agent/, system_prompt)
  end

  def test_call_returns_error_when_the_judge_replies_badly_twice
    SkillBench::Client.expects(:call).twice.returns(reply('not json', 10), reply('still not json', 20))

    result = SkillBench::Judge::Judge.call(prompt: 'prompt')

    refute result[:success]
    assert_match(/Invalid JSON.*still not json/, result[:response][:error][:message])
    assert_equal [{ total_tokens: 10 }, { total_tokens: 20 }], result[:judge_usage]
  end

  def test_call_asks_once_more_after_a_reply_that_cannot_be_scored
    ['not json', '{"dimensions": {"correctness": {}}}'].each do |bad_reply|
      SkillBench::Client.expects(:call).twice.returns(reply(bad_reply, 10), reply(judge_json, 20))

      result = SkillBench::Judge::Judge.call(prompt: 'prompt')

      assert result[:success]
      assert_equal 28, result[:response][:judge_response].dimensions['correctness'][:score]
      assert_equal [{ total_tokens: 10 }, { total_tokens: 20 }], result[:judge_usage]
    end
  end

  def test_the_second_request_does_not_get_the_cached_bad_reply
    replies = [reply('not json', 10), reply(judge_json, 20)]
    provider = Object.new
    provider.define_singleton_method(:call) { |**| replies.shift }
    SkillBench::Clients::ProviderRegistry.stubs(:for).returns(provider)
    original = ENV.fetch('SKILL_BENCH_CACHE', nil)
    ENV['SKILL_BENCH_CACHE'] = '1'
    SkillBench::Services::ResponseCache.clear

    assert SkillBench::Judge::Judge.call(prompt: 'prompt')[:success]
    assert_empty replies
  ensure
    ENV['SKILL_BENCH_CACHE'] = original
    SkillBench::Services::ResponseCache.clear
  end

  def test_call_asks_once_more_after_a_cut_off_reply
    request = stub_openai(['length', '{"dimen'], ['stop', judge_json])

    result = judge_with(:openai)

    assert result[:success]
    assert_equal 28, result[:response][:judge_response].dimensions['correctness'][:score]
    assert_equal [{ 'total_tokens' => 15 }] * 2, result[:judge_usage]
    assert_requested request, times: 2
  end

  def test_call_fails_when_both_replies_are_cut_off
    request = stub_openai(['length', '{"dimen'])

    result = judge_with(:openai)

    refute result[:success]
    assert_equal 'Model stopped: length', result[:response][:error][:message]
    assert_equal [{ 'total_tokens' => 15 }] * 2, result[:judge_usage]
    refute result.key?(:finish_reason)
    assert_requested request, times: 2
  end

  def test_call_does_not_ask_again_after_a_cut_off_anthropic_reply
    body = { content: [{ type: 'text', text: '{"dimen' }], stop_reason: 'max_tokens', usage: { input_tokens: 10, output_tokens: 5 } }
    request = stub_request(:post, 'https://api.anthropic.com/v1/messages')
              .to_return(status: 200, body: body.to_json, headers: { 'Content-Type' => 'application/json' })

    result = judge_with(:anthropic)

    refute result[:success]
    assert_equal 'Model stopped: max_tokens', result[:response][:error][:message]
    assert_requested request, times: 1
  end

  private

  def judge_with(provider)
    SkillBench::Judge::Judge.call(prompt: 'prompt', client_params: { provider: provider, api_key: 'k' })
  end

  # Answers with each [finish reason, content] pair in turn; the last one repeats.
  def stub_openai(*replies)
    responses = replies.map do |reason, content|
      body = { choices: [{ finish_reason: reason, message: { role: 'assistant', content: content } }], usage: { total_tokens: 15 } }
      { status: 200, body: body.to_json, headers: { 'Content-Type' => 'application/json' } }
    end
    stub_request(:post, 'https://api.openai.com/v1/chat/completions').to_return(*responses)
  end

  def reply(content, tokens)
    { success: true, usage: { total_tokens: tokens }, response: { message: { 'content' => content } } }
  end

  def judge_json
    {
      dimensions: {
        correctness: { score: 28, max_score: 30, reasoning: 'Good work' }
      },
      overall_reasoning: 'Overall solid'
    }.to_json
  end
end
