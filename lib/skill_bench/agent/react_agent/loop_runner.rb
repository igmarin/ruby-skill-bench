# frozen_string_literal: true

require_relative 'step'
require_relative 'conversation'

module SkillBench
  module Agent
    class ReactAgent
      # Executes the ReAct loop iterations until completion or max iterations.
      class LoopRunner
        # Executes the loop.
        #
        # @param prompts [String, Array<String>] The user task, followed by any follow-up messages.
        #   Each one is sent after the agent's final reply to the one before.
        # @param max_iterations [Integer] The maximum steps for the whole conversation, across all turns.
        # @param config [Hash] The configuration for the Step execution.
        # @return [Hash] A result hash indicating success or failure. A run that hits the
        #   step limit fails with `cut_off: true` and its last message as :content.
        #   With follow-ups, the response also carries the transcript as :conversation.
        def self.call(prompts, max_iterations, config)
          conversation = Conversation.new(prompts)
          iterations_log = []
          total_usage = empty_usage

          1.upto(max_iterations) do |step_count|
            conversation.open_turn

            step_result = Step.call(conversation.messages, config)
            iteration = step_result[:iteration]
            iterations_log << conversation.label(attach_step_number(iteration, step_count)) if iteration
            total_usage = add_usage(total_usage, step_result[:usage])

            if step_result[:continue]
              conversation.continue_turn(step_result[:messages])
              next
            end

            result = step_result[:result] || { success: false, response: { error: { message: 'Step returned no result' } } }
            return finalize(result, iterations_log, total_usage) unless result[:success]

            conversation.close_turn(step_result[:messages], result[:response][:content])
            return finalize(add_to_response(result, conversation.to_response), iterations_log, total_usage) if conversation.finished?
          end

          finalize(cut_off_result(iterations_log, conversation), iterations_log, total_usage)
        rescue StandardError => e
          SkillBench::ErrorLogger.log_error(e, 'ReactAgent Error')
          finalize(
            { success: false, response: { error: { message: e.message } } },
            iterations_log,
            total_usage
          )
        end

        # Builds the result of a run that hit the step limit.
        #
        # @param iterations_log [Array<Hash>] Collected iteration metadata.
        # @param conversation [Conversation] The turns so far.
        # @return [Hash] A failed result carrying the agent's last message.
        def self.cut_off_result(iterations_log, conversation)
          spoken = iterations_log.reject { |iteration| iteration[:thought].strip.empty? }
          last = spoken.last || {}
          error = { message: Agent::ReactAgent::MAX_ITERATIONS_REACHED }
          result = { success: false, response: { error: error, cut_off: true, content: last[:thought].to_s } }
          add_to_response(result, conversation.to_response(last))
        end

        # Merges extra fields into a result's response.
        #
        # @param result [Hash] The result hash.
        # @param extra [Hash] Fields to add to :response.
        # @return [Hash] A new result hash.
        def self.add_to_response(result, extra)
          result.merge(response: (result[:response] || {}).merge(extra))
        end

        # Attaches the step number to an iteration hash.
        #
        # @param iteration [Hash] The iteration metadata from a Step.
        # @param step_count [Integer] The current step number.
        # @return [Hash] The iteration with :step_number added.
        def self.attach_step_number(iteration, step_count)
          iteration.merge(step_number: step_count)
        end

        # Merges the collected iterations and accumulated usage into the response.
        #
        # @param result [Hash] The final result hash from the loop.
        # @param iterations_log [Array<Hash>] Collected iteration metadata.
        # @param total_usage [Hash] Summed token usage across all iterations.
        # @return [Hash] The result with :iterations and :usage injected into :response.
        def self.finalize(result, iterations_log, total_usage)
          add_to_response(result, iterations: iterations_log, usage: total_usage)
        end

        # A zeroed token-usage accumulator.
        #
        # @return [Hash] Usage hash with prompt/completion/total token counts set to zero.
        def self.empty_usage
          { prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 }
        end

        # Adds a single step's usage onto a running total.
        #
        # @param total [Hash] The running usage total.
        # @param usage [Hash, nil] A step's usage hash (may be nil or empty).
        # @return [Hash] A new summed usage hash.
        def self.add_usage(total, usage)
          usage ||= {}
          {
            prompt_tokens: total[:prompt_tokens] + token_count(usage, :prompt_tokens),
            completion_tokens: total[:completion_tokens] + token_count(usage, :completion_tokens),
            total_tokens: total[:total_tokens] + token_count(usage, :total_tokens)
          }
        end

        # Reads a token count from a usage hash, tolerating string keys.
        #
        # @param usage [Hash] The usage hash.
        # @param key [Symbol] The usage key (e.g. :prompt_tokens).
        # @return [Integer] The token count, or zero when absent.
        def self.token_count(usage, key)
          (usage[key] || usage[key.to_s] || 0).to_i
        end
      end
    end
  end
end
