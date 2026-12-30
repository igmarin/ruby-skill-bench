# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Clients
    # How OpenAI-compatible providers treat the finish reason of a reply.
    class FinishReasonTest < Minitest::Test
      USAGE = { prompt_tokens: 10, completion_tokens: 5, total_tokens: 15 }.freeze
      PARTIAL = { role: 'assistant', content: 'partial' }.freeze
      private_constant :USAGE, :PARTIAL

      def setup
        Config.reset
      end

      def test_a_reply_stopped_at_the_length_limit_is_an_error
        assert_stopped 'length', call_with(finish_reason: 'length', message: PARTIAL)
      end

      def test_a_filtered_reply_is_an_error
        assert_stopped 'content_filter', call_with(finish_reason: 'content_filter', message: PARTIAL)
      end

      def test_the_other_cut_off_reasons_are_errors
        %w[model_length error insufficient_system_resource].each do |reason|
          assert_stopped reason, call_with(finish_reason: reason, message: PARTIAL)
        end
      end

      def test_a_cut_off_reply_keeps_its_token_usage
        %w[length content_filter].each do |reason|
          usage = call_with(finish_reason: reason, message: PARTIAL)[:usage]

          assert_equal USAGE, usage.transform_keys(&:to_sym), reason
        end
      end

      def test_a_cut_off_reply_without_content_reports_the_finish_reason
        [{ message: { role: 'assistant', content: nil } }, {}].each do |choice|
          assert_stopped 'length', call_with(finish_reason: 'length', **choice)
        end
      end

      def test_a_cut_off_reply_is_recognised_without_a_json_content_type
        assert_stopped 'length', call_with(content_type: nil, finish_reason: 'length', message: PARTIAL)
      end

      def test_a_finished_reply_succeeds
        [{ finish_reason: 'stop' }, { finish_reason: nil }, {}].each do |finish|
          result = call_with(message: { role: 'assistant', content: 'Hello' }, **finish)

          assert result[:success], "failed with #{finish}"
          assert_equal 'Hello', result[:response][:message]['content'], finish
          refute result.key?(:finish_reason), finish
        end
      end

      def test_a_reply_that_stops_for_tool_calls_succeeds
        call = { id: 'c1', type: 'function', function: { name: 'read_file', arguments: '{}' } }

        result = call_with(finish_reason: 'tool_calls', message: { role: 'assistant', content: nil, tool_calls: [call] })

        assert result[:success]
        assert_equal 'read_file', result[:response][:message]['tool_calls'].first.dig('function', 'name')
      end

      private

      # Sends one request that is answered with the given choice.
      def call_with(content_type: 'application/json', **choice)
        stub_request(:post, 'https://api.openai.com/v1/chat/completions')
          .to_return(status: 200, body: { choices: [choice], usage: USAGE }.to_json, headers: { 'Content-Type' => content_type }.compact)
        Providers::OpenAI.call(api_key: 'test_key', system_prompt: 'System', messages: [{ role: 'user', content: 'Hi' }],
                               base_url: 'https://api.openai.com')
      end

      def assert_stopped(reason, result)
        refute result[:success], reason
        assert_equal "Model stopped: #{reason}", result[:response][:error][:message]
      end
    end
  end
end
