# frozen_string_literal: true

require_relative '../../client'
require_relative 'tool_executor'
require_relative 'tool_log'

module SkillBench
  module Agent
    class ReactAgent
      # Service object responsible for executing a single step of the ReAct loop.
      class Step
        # Executes one iteration of reasoning and potential tool usage.
        #
        # @param messages [Array<Hash>] The conversation history.
        # @param config [Hash] Configuration for this step (client params, system prompt, working dir).
        # @return [Hash] Step outcome containing :continue (boolean), :result (hash, if finished),
        #   :usage (token usage for this step), and :messages (unless the step failed).
        def self.call(messages, config)
          messages = messages.dup
          client_result = Client.call(
            system_prompt: config[:system_prompt],
            messages: messages,
            tools: Tools.definitions,
            **config[:client_params]
          )
          usage = client_result[:usage] || {}

          return client_failure(client_result, usage) unless client_result[:success]

          response_msg = client_result.dig(:response, :message)
          return empty_reply('Empty response from LLM', usage) unless response_msg

          messages << response_msg

          tool_calls = response_msg['tool_calls']
          # Symbol key: the parser's fallback for a non-JSON content type.
          content = response_msg.values_at('content', :content).compact.first
          tool_calls_array = Array(tool_calls)
          thought = content.to_s

          return final_reply(content, usage, messages) if tool_calls_array.empty?

          if thought.strip.length.positive?
            warn "\n=== Agent Thought ==="
            warn content
          end

          tool_results = ToolExecutor.call(tool_calls, config[:working_dir], config[:container_id])
          messages.concat(tool_results)

          tools_used = tool_calls_array.map { |tc| tc.dig('function', 'name') }.compact
          observation_summary = Array(tool_results).map { |tr| tr[:content] || tr['content'] }.compact.join(', ')

          {
            continue: true,
            messages: messages,
            usage: usage,
            iteration: build_iteration(
              thought: thought, tools_used: tools_used, observation_summary: observation_summary,
              tool_log: ToolLog.call(tool_calls_array, Array(tool_results))
            )
          }
        end

        # The step outcome for a reply that carries nothing to act on.
        #
        # @param message [String] What was missing.
        # @param usage [Hash] Token usage for this step.
        # @return [Hash] A failed, final step outcome.
        def self.empty_reply(message, usage)
          {
            continue: false,
            result: { success: false, response: { error: { message: message } } },
            usage: usage,
            iteration: build_iteration(thought: '', tools_used: [], observation_summary: message)
          }
        end
        private_class_method :empty_reply

        # The step outcome for a reply with no tool calls, which ends the loop.
        #
        # @param content [String, nil] The reply text.
        # @param usage [Hash] Token usage for this step.
        # @param messages [Array<Hash>] The history, ending with this reply.
        # @return [Hash] A final step outcome; failed when the reply is blank.
        def self.final_reply(content, usage, messages)
          text = content.to_s
          return empty_reply('Empty reply from LLM', usage) if text.strip.empty?

          {
            continue: false,
            messages: messages,
            result: { success: true, response: { content: content } },
            usage: usage,
            iteration: build_iteration(thought: text, tools_used: [], observation_summary: '')
          }
        end
        private_class_method :final_reply

        # The step outcome for a failed client call.
        #
        # @param client_result [Hash] The failed client result.
        # @param usage [Hash] Token usage for this step.
        # @return [Hash] A final step outcome carrying the client's error.
        def self.client_failure(client_result, usage)
          error_msg = client_result.dig(:response, :error, :message) || 'Unknown error'
          {
            continue: false,
            result: client_result,
            usage: usage,
            iteration: build_iteration(thought: '', tools_used: [], observation_summary: error_msg)
          }
        end
        private_class_method :client_failure

        # Builds an iteration metadata hash.
        #
        # @param thought [String] The agent's reasoning for this step.
        # @param tools_used [Array<String>] Names of tools invoked.
        # @param observation_summary [String] Summary of tool results.
        # @param tool_log [Array<Hash>] One {ToolLog} entry per tool call.
        # @return [Hash] Iteration metadata.
        def self.build_iteration(thought:, tools_used:, observation_summary:, tool_log: [])
          {
            thought: thought,
            tools_used: tools_used,
            observation_summary: observation_summary,
            tool_log: tool_log
          }
        end
      end
    end
  end
end
