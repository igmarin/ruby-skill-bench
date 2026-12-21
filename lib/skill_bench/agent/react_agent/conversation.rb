# frozen_string_literal: true

module SkillBench
  module Agent
    class ReactAgent
      # Tracks the turns of a run. A turn is one user message and the agent's final reply to it.
      class Conversation
        attr_reader :messages

        # @param prompts [String, Array<String>] The task, followed by any follow-up messages.
        def initialize(prompts)
          @pending = Array(prompts)
          @multi_turn = @pending.size > 1
          @messages = []
          @transcript = []
          @turn = 0
        end

        # Sends the next user message when the last one has been answered.
        #
        # @return [void]
        def open_turn
          return if unanswered?

          prompt = @pending.shift
          @turn += 1
          @messages += [{ role: 'user', content: prompt }]
          @transcript << { turn: @turn, speaker: 'user', text: prompt }
        end

        # Records a step that called tools, so the turn goes on.
        #
        # @param messages [Array<Hash>] The message history after the step.
        # @return [void]
        def continue_turn(messages)
          @messages = messages
        end

        # Records the agent's final reply to the current user message.
        #
        # @param messages [Array<Hash>] The message history, ending with the reply.
        # @param text [String] The reply text.
        # @return [void]
        def close_turn(messages, text)
          *earlier, reply = messages
          # Providers reject an empty tool_calls list when the reply is sent back.
          @messages = [*earlier, reply.reject { |key, _| key.to_s == 'tool_calls' }]
          @transcript << { turn: @turn, speaker: 'agent', text: text }
        end

        # Whether every user message has been answered.
        #
        # @return [Boolean] true when no message is waiting to be sent.
        def finished?
          @pending.empty?
        end

        # Labels a step with its turn. Single-turn runs keep their original shape.
        #
        # @param iteration [Hash] Iteration metadata.
        # @return [Hash] The metadata, with :turn in a multi-turn run.
        def label(iteration)
          @multi_turn ? iteration.merge(turn: @turn) : iteration
        end

        # The transcript to add to the response of a multi-turn run.
        #
        # @param last_spoken [Hash] The last iteration with text. It stands in for the
        #   reply when the step limit ended the run in the middle of that turn.
        # @return [Hash] The transcript under :conversation, or an empty hash for a single turn.
        def to_response(last_spoken = {})
          return {} unless @multi_turn
          return { conversation: @transcript } unless unanswered? && last_spoken[:turn] == @turn

          { conversation: [*@transcript, { turn: @turn, speaker: 'agent', text: last_spoken[:thought] }] }
        end

        private

        def unanswered?
          @transcript.last&.fetch(:speaker) == 'user'
        end
      end
    end
  end
end
