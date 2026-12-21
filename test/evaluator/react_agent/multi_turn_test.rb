# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class MultiTurnTest < Minitest::Test
    def setup
      @requests = []
      Tools.stubs(:execute).returns('content')
    end

    def test_sends_each_follow_up_after_a_final_reply
      reply_with(tool('Looking'), text('Plan A', 'tool_calls' => []), text('Still plan A'))

      result = run_agent(['Task', 'Are you sure?'], 10)

      assert result[:success]
      assert_equal 'Still plan A', result[:response][:content]
      assert_equal [
        { turn: 1, speaker: 'user', text: 'Task' },
        { turn: 1, speaker: 'agent', text: 'Plan A' },
        { turn: 2, speaker: 'user', text: 'Are you sure?' },
        { turn: 2, speaker: 'agent', text: 'Still plan A' }
      ], result[:response][:conversation]
      assert_equal([1, 1, 2], result[:response][:iterations].map { |iteration| iteration[:turn] })
      refute_includes @requests[1].to_s, 'Are you sure?'
      assert_equal [{ 'role' => 'assistant', 'content' => 'Plan A' }, { role: 'user', content: 'Are you sure?' }], @requests.last.last(2)
    end

    def test_max_iterations_covers_the_whole_conversation
      reply_with(text('One'), tool('Checking'), text('never requested'))

      response = run_agent(%w[Task Second Third], 2)[:response]

      assert response[:cut_off]
      assert_equal(%w[Task One Second Checking], response[:conversation].map { |message| message[:text] })
    end

    def test_running_out_between_turns_is_a_cut_off_and_drops_unsent_messages
      reply_with(text('One'), text('never requested'))

      response = run_agent(%w[Task Second], 1)[:response]

      assert response[:cut_off]
      assert_equal(%w[Task One], response[:conversation].map { |message| message[:text] })
    end

    def test_a_provider_error_in_a_later_turn_fails_the_run
      reply_with(text('One'), { success: false, response: { error: { message: 'Network Error: down' } } })

      result = run_agent(%w[Task Second], 5)

      refute result[:success]
      refute result[:response][:cut_off]
      assert_equal 'Network Error: down', result[:response][:error][:message]
    end

    def test_a_single_message_keeps_the_original_shape
      reply_with(text('Done'))

      response = run_agent('Task', 5)[:response]

      refute response.key?(:conversation)
      refute response[:iterations].first.key?(:turn)
    end

    private

    def run_agent(prompts, max_iterations)
      Agent::ReactAgent::LoopRunner.call(prompts, max_iterations, { working_dir: Dir.pwd, client_params: {} })
    end

    def reply_with(*replies)
      Client.stubs(:call).with { |args| @requests << args[:messages].dup }.returns(*replies)
    end

    def text(content, extra = {})
      { success: true, response: { message: { 'role' => 'assistant', 'content' => content }.merge(extra) } }
    end

    def tool(content)
      text(content, 'tool_calls' => [{ 'id' => 'c1', 'function' => { 'name' => 'read_file', 'arguments' => '{"path":"a"}' } }])
    end
  end
end
