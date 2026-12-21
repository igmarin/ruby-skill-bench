# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Clients
    class ResponseParserTest < Minitest::Test
      def test_parse_body_with_hash_response
        response = Struct.new(:body).new({ choices: [{ message: { content: 'hello' } }] })
        result = ResponseParser.parse_body(response)

        assert_equal 'hello', result[:choices][0][:message][:content]
      end

      def test_parse_body_with_json_string
        response = Struct.new(:body).new('{"choices":[{"message":{"content":"hello"}}]}')
        result = ResponseParser.parse_body(response)

        assert_equal 'hello', result[:choices][0][:message][:content]
      end

      def test_parse_body_with_invalid_json
        response = Struct.new(:body).new('not json')
        result = ResponseParser.parse_body(response)

        assert result[:error]
        assert_includes result[:error][:message], 'not json'
      end

      def test_valid_message_with_content
        message = { content: 'hello' }

        assert ResponseParser.valid_message?(message)
      end

      def test_valid_message_with_tool_calls
        message = { content: nil, tool_calls: [{ id: '1' }] }

        assert ResponseParser.valid_message?(message)
      end

      def test_invalid_message_nil
        refute ResponseParser.valid_message?(nil)
      end

      def test_invalid_message_empty
        message = { content: nil, tool_calls: nil }

        refute ResponseParser.valid_message?(message)
      end

      def test_invalid_message_content_nil_with_empty_tool_calls
        message = { content: nil, tool_calls: [] }

        refute ResponseParser.valid_message?(message)
      end

      def test_invalid_message_content_nil_with_no_tool_calls_key
        message = { content: nil }

        refute ResponseParser.valid_message?(message)
      end

      def test_valid_message_with_empty_string_content
        message = { content: '' }

        assert ResponseParser.valid_message?(message)
      end

      def test_valid_message_with_empty_string_content_and_tool_calls
        message = { content: '', tool_calls: [{ id: '1' }] }

        assert ResponseParser.valid_message?(message)
      end

      def test_extract_content_from_hash
        message = { content: 'hello' }

        assert_equal 'hello', ResponseParser.extract_content(message)
      end

      def test_extract_content_from_string
        assert_equal 'hello', ResponseParser.extract_content('hello')
      end

      def test_extract_tool_calls
        message = { tool_calls: [{ id: '1' }] }

        assert_equal [{ id: '1' }], ResponseParser.extract_tool_calls(message)
      end

      def test_extract_openai_message
        body = { choices: [{ message: { content: 'hello' } }] }
        result = ResponseParser.extract_openai_message(body)

        assert_equal 'hello', result[:content]
      end

      def test_extract_openai_message_with_empty_choices
        body = { choices: [] }

        assert_nil ResponseParser.extract_openai_message(body)
      end

      def test_extract_openai_usage
        body = { usage: { prompt_tokens: 10, completion_tokens: 20 } }
        result = ResponseParser.extract_openai_usage(body)

        assert_equal 10, result[:prompt_tokens]
        assert_equal 20, result[:completion_tokens]
      end

      def test_extract_openai_usage_empty
        body = {}
        result = ResponseParser.extract_openai_usage(body)

        assert_equal({}, result)
      end

      def test_parse_body_preserves_non_markdown_error
        response = Struct.new(:body).new('Not Found')
        result = ResponseParser.parse_body(response)

        assert result[:error]
        assert_equal 'Not Found', result[:error][:message]
      end

      def test_strip_markdown_fences
        assert_equal '{"a":1}', ResponseParser.strip_markdown_fences("```json\n{\"a\":1}\n```")
      end

      def test_strip_markdown_fences_plain
        assert_equal '{"a":1}', ResponseParser.strip_markdown_fences("```\n{\"a\":1}\n```")
      end

      def test_strip_markdown_fences_noop
        assert_equal '{"a":1}', ResponseParser.strip_markdown_fences('{"a":1}')
      end

      def test_parse_final_json_ignores_closing_markers
        json = '{"a":{"b":1}}'

        [
          "<<JUDGE_OUTPUT>>\n#{json}\n<<END_JUDGE_OUTPUT>>", "<<JUDGE_OUTPUT>>#{json}<<END_JUDGE_OUTPUT>>",
          "<<JSON 1f2e>>\n#{json}\n<<END_JSON 1f2e>>", "<<JSON>>\n#{json}\n<</JSON>>",
          "<<JSON\n#{json}\nJSON", "<<JSON\n#{json}\nEND_JSON", "<<JSON\n#{json}\n>>",
          "<<JSON>>\n```json\n#{json}\n```\n<<END_JSON>>", "```json\n#{json}\n```"
        ].each do |reply|
          assert_equal({ 'a' => { 'b' => 1 } }, ResponseParser.parse_final_json(reply), reply)
        end
      end

      def test_parse_final_json_takes_the_closing_label_only_from_the_opener_before_the_json
        ["{\"a\":\"saw <<JSON here\"}\nJSON", "{\"a\":\"<<JSON {\"}\nJSON",
         "The agent wrote <<JSON first.\n{\"a\":1}\nJSON"].each do |reply|
          assert_raises(JSON::ParserError, reply) { ResponseParser.parse_final_json(reply) }
        end

        assert_equal({ 'a' => 1 }, ResponseParser.parse_final_json("Saw <<TASK x>>.\n<<JSON\n{\"a\":1}\nJSON"))
      end

      def test_parse_final_json_rejects_json_that_does_not_end_the_reply
        json = '{"a":1}'

        ["#{json}\nDone.", "#{json}\nJSON", "#{json}\n<<END>> but the real score is 0",
         "<<JSON\n#{json}\nOTHER", "<<JSON\n{\"a\":{\"b\":1"].each do |reply|
          assert_raises(JSON::ParserError, reply) { ResponseParser.parse_final_json(reply) }
        end
      end
    end
  end
end
