# frozen_string_literal: true

require_relative '../base_client'
require_relative '../provider_registry'

module SkillBench
  module Clients
    module Providers
      # Anthropic Claude-specific LLM client.
      # Uses the Messages API endpoint with Claude models.
      class Anthropic < BaseClient
        SkillBench::Clients::ProviderRegistry.register(:anthropic, self)

        VERSION = '2023-06-01'

        # Returns the provider identifier.
        #
        # @return [Symbol]
        def provider_name
          :anthropic
        end

        protected

        # Returns the base URL for Anthropic API.
        #
        # @return [String]
        def base_url
          @base_url_config || 'https://api.anthropic.com'
        end

        # Returns the request path for the Messages API.
        #
        # @return [String]
        def request_path
          @request_path_config || '/v1/messages'
        end

        # Returns the headers required for Anthropic API.
        #
        # @return [Hash]
        def request_headers
          {
            'x-api-key' => @api_key,
            'anthropic-version' => VERSION,
            'Content-Type' => 'application/json'
          }
        end

        # Standardizes the request body for Anthropic's Messages API.
        #
        # @return [Hash]
        def request_body
          body = {
            model: @model,
            # Thinking counts against this too. Set for claude-sonnet-5-5, not yet measured.
            max_tokens: 16_000,
            system: @system_prompt,
            messages: translate_messages(@messages)
          }
          body[:tools] = self.class.translate_tools(@tools) if @tools&.any?
          body
        end

        private

        # A 200 can still be a cut-off or refused reply; report it as a failure.
        def handle_response(response)
          result = super
          return result unless result[:success]

          body = result[:response]
          stop = body[:stop_reason] || body['stop_reason']
          return result unless %w[refusal max_tokens model_context_window_exceeded].include?(stop)

          ResponseBuilder.error(message: "Model stopped: #{stop}").merge(usage: result[:usage])
        end

        def extract_message(body)
          content_blocks = body[:content] || body['content']
          return default_message unless content_blocks.is_a?(Array)

          grouped = content_blocks.group_by { |block| block_type(block) }
          message = build_base_message(grouped)
          add_tool_calls(message, grouped) if grouped['tool_use']&.any?
          # Replayed as-is: thinking blocks must go back unchanged.
          message['content_blocks'] = content_blocks
          message
        end

        def default_message
          { 'role' => 'assistant', 'content' => '' }
        end

        def block_type(block)
          (block[:type] || block['type']).to_s
        end

        # A reply can hold several text blocks, for example around a tool call; keep them all.
        def build_base_message(grouped)
          texts = (grouped['text'] || []).map { |block| extract_text(block) }.reject(&:empty?)
          { 'role' => 'assistant', 'content' => texts.join("\n\n") }
        end

        def extract_text(text_block)
          (text_block[:text] || text_block['text']).to_s
        end

        def add_tool_calls(message, grouped)
          message['tool_calls'] = grouped['tool_use'].map do |block|
            {
              'id' => block[:id] || block['id'],
              'type' => 'function',
              'function' => {
                'name' => block[:name] || block['name'],
                'arguments' => (block[:input] || block['input']).to_json
              }
            }
          end
        end

        # Extracts token usage from Anthropic's response.
        #
        # @param body [Hash]
        # @return [Hash]
        def extract_usage(body)
          usage = body[:usage] || body['usage'] || {}
          input = usage[:input_tokens] || usage['input_tokens'] || 0
          output = usage[:output_tokens] || usage['output_tokens'] || 0
          {
            prompt_tokens: input,
            completion_tokens: output,
            total_tokens: input + output
          }
        end

        # Translates a list of messages to Anthropic's expected format.
        # Handles user, assistant, and tool result message types.
        #
        # @param messages [Array<Hash>] List of standardized messages.
        # @return [Array<Hash>] List of messages formatted for Anthropic.
        def translate_messages(messages)
          turns = messages.map { |msg| translate_single_message(msg) }
          merged = turns.chunk_while { |first, second| tool_results?(first) && tool_results?(second) }
          merged.map do |group|
            group.size == 1 ? group.first : { role: 'user', content: group.flat_map { |turn| turn[:content] } }
          end
        end

        def tool_results?(turn)
          content = turn[:content]
          turn[:role] == 'user' && content.is_a?(Array) && content.all? { |block| block[:type] == 'tool_result' }
        end

        # Translates a single message to Anthropic format.
        def translate_single_message(msg)
          klass = self.class
          role = (msg[:role] || msg['role']).to_s
          case role
          when 'assistant' then klass.translate_assistant_message(msg)
          when 'tool'      then klass.translate_tool_message(msg)
          else
            { role: role, content: msg[:content] || msg['content'] }
          end
        end

        class << self
          # Translates standard tool definitions to Anthropic tool format.
          #
          # @param tools [Array<Hash>] List of tool definitions.
          # @return [Array<Hash>] Translated tools for Anthropic.
          def translate_tools(tools)
            tools.map do |tool|
              {
                name: tool.dig(:function, :name) || tool.dig('function', 'name'),
                description: tool.dig(:function, :description) || tool.dig('function', 'description'),
                input_schema: tool.dig(:function, :parameters) || tool.dig('function', 'parameters')
              }
            end
          end

          # Translates assistant message with tool calls to Anthropic format.
          #
          # @param msg [Hash] The assistant message.
          # @return [Hash] Translated message for Anthropic.
          def translate_assistant_message(msg)
            raw = msg[:content_blocks] || msg['content_blocks']
            return { role: 'assistant', content: raw } if raw

            content = []
            text = msg[:content] || msg['content']
            content << { type: 'text', text: text } if text && !text.empty?

            (msg[:tool_calls] || msg['tool_calls'])&.each do |tool_call|
              content << build_tool_use_block(tool_call)
            end

            { role: 'assistant', content: content }
          end

          # Translates tool result message to Anthropic format.
          #
          # @param msg [Hash] The tool result message.
          # @return [Hash] Translated message for Anthropic.
          def translate_tool_message(msg)
            {
              role: 'user',
              content: [
                {
                  type: 'tool_result',
                  tool_use_id: msg[:tool_call_id] || msg['tool_call_id'],
                  content: msg[:content] || msg['content']
                }
              ]
            }
          end

          private

          def build_tool_use_block(tool_call)
            {
              type: 'tool_use',
              id: tool_call[:id] || tool_call['id'],
              name: tool_call.dig(:function, :name) || tool_call.dig('function', 'name'),
              input: parse_tool_arguments(tool_call.dig(:function, :arguments) || tool_call.dig('function', 'arguments'))
            }
          end

          def parse_tool_arguments(args_raw)
            return nil if args_raw.nil?
            return args_raw if args_raw.is_a?(Hash)
            return nil unless args_raw.is_a?(String)

            JSON.parse(args_raw)
          rescue JSON::ParserError
            nil
          end
        end
      end
    end
  end
end
