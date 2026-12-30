# frozen_string_literal: true

require 'json'

module SkillBench
  module Clients
    # Parses LLM provider responses and extracts messages and usage data.
    # Handles JSON parsing, message extraction, and validation.
    class ResponseParser
      # Finish reasons of a reply that the provider cut off or filtered.
      CUT_OFF_REASONS = %w[length content_filter model_length error insufficient_system_resource].freeze

      # Parses the response body into a Hash.
      #
      # @param response [Faraday::Response] The HTTP response
      # @return [Hash] Parsed response body
      def self.parse_body(response)
        return response.body if response.body.is_a?(Hash)
        return { error: { message: response.body.to_s } } if response.body.is_a?(Array)

        JSON.parse(response.body, symbolize_names: true)
      rescue JSON::ParserError
        { error: { message: response.body.to_s } }
      end

      # Strips markdown code fences from a string if present.
      #
      # @param text [String] The text to clean
      # @return [String] Cleaned text
      def self.strip_markdown_fences(text)
        return text unless text.is_a?(String)

        if text.start_with?('```')
          lines = text.each_line.to_a
          lines.shift if lines.first&.strip&.start_with?('```')
          lines.pop if lines.last&.strip == '```'
          lines.join.strip
        else
          text
        end
      end

      # Parses the JSON object that ends a model reply, fenced or not.
      #
      # Models may reason in the text before the JSON. Only an object that runs to
      # the end of the reply counts, so JSON quoted earlier in the text is ignored.
      # Closing markers such as `<<END_JSON>>` may follow it; other text may not.
      #
      # @param reply [String] The model's reply text
      # @return [Object] The parsed JSON
      # @raise [JSON::ParserError] if the reply does not end with valid JSON
      def self.parse_final_json(reply)
        text = reply.strip
        json_end = text.rindex('}').to_i
        text.enum_for(:scan, '{').each do
          json_start = Regexp.last_match.begin(0)
          data = JSON.parse(text[json_start..json_end])
          return data if only_markers?(text[(json_end + 1)..], text[0...json_start])
        rescue JSON::ParserError
          next
        end
        JSON.parse(text.delete_suffix('```').rstrip)
      end

      # Checks that the text after the JSON is only code fences or `<<...>>` markers.
      #
      # @param tail [String] The text after the JSON
      # @param lead [String] The text before the JSON; a `<<LABEL` that ends it allows a bare `LABEL` in the tail
      # @return [Boolean] True if nothing else follows the JSON
      def self.only_markers?(tail, lead)
        label = lead[/<<(\w++)[ \w-]*+(?:>>)?+\s*+(?:```\w*+)?+\s*+\z/, 1]
        marker = %r{```|<</?\w[\w -]*>>|>>}
        marker = /#{marker}|\b(?:END_)?#{label}\b/ if label
        tail.gsub(marker, '').strip.empty?
      end
      private_class_method :only_markers?

      # Checks if a message is valid (has content or tool calls).
      #
      # @param message [Hash, String, nil] The message to validate
      # @return [Boolean] True if the message is valid
      def self.valid_message?(message)
        return false if message.nil?

        content = extract_content(message)
        tool_calls = extract_tool_calls(message)

        !content.nil? || !Array(tool_calls).empty?
      end

      # Extracts the content from a message.
      #
      # @param message [Hash, String] The message
      # @return [String, nil] The content or nil
      def self.extract_content(message)
        return message unless message.is_a?(Hash)

        message[:content] || message['content']
      end

      # Extracts tool calls from a message.
      #
      # @param message [Hash] The message
      # @return [Array, nil] The tool calls or nil
      def self.extract_tool_calls(message)
        return nil unless message.is_a?(Hash)

        message[:tool_calls] || message['tool_calls']
      end

      # Extracts the message from an OpenAI-compatible response body.
      #
      # @param body [Hash] The parsed response body
      # @return [Hash, nil] The message or nil
      def self.extract_openai_message(body)
        choices = body[:choices] || body['choices']
        return nil unless choices&.any?

        choices.first[:message] || choices.first['message']
      end

      # Tells why an OpenAI-compatible reply was cut off.
      #
      # @param body [Hash] The parsed response body
      # @return [String, nil] The finish reason of the first choice if it is one of
      #   {CUT_OFF_REASONS}, otherwise nil
      def self.cut_off_reason(body)
        choices = body[:choices] || body['choices']
        return nil unless choices&.any?

        reason = choices.first[:finish_reason] || choices.first['finish_reason']
        reason if CUT_OFF_REASONS.include?(reason)
      end

      # Extracts usage data from an OpenAI-compatible response.
      #
      # @param body [Hash] The parsed response body
      # @return [Hash] Usage data
      def self.extract_openai_usage(body)
        body[:usage] || body['usage'] || {}
      end
    end
  end
end
