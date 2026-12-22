# frozen_string_literal: true

module SkillBench
  module Judge
    # Lays out one run's evidence as separate judge-prompt sections.
    #
    # Agent-controlled text goes through the caller's fence. Text the harness adds
    # stays outside it and is labelled, so the judge never reads it as the agent's words.
    class EvidenceSections
      # Section heading, fence label, evidence key and the note for an empty section.
      SECTIONS = [
        ['Agent Final Message', 'FINAL_MESSAGE', :final_message, 'the run ended without a message from the agent.'],
        ['Code Changes (git diff)', 'DIFF', :diff, 'the run left no file changes, not counting gitignored files.'],
        ['Files Written Under .git', 'GIT_DIR_FILES', :git_files, 'the run left no files of its own under .git.'],
        ['Tool Log', 'TOOL_LOG', :tool_log, 'the run made no tool calls.']
      ].freeze

      # Note shown when the step limit ended the run.
      CUT_OFF_NOTE = "Harness note: the run was stopped at its step limit. The agent's last message is shown instead of a final one."

      # Formats the sections. A multi-turn run gets a conversation instead of the final message.
      #
      # @param evidence [Hash] Text under :final_message, :diff, :git_files and :tool_log, plus :cut_off
      #   and, for a multi-turn run, the turns under :conversation.
      # @yieldparam label [String] The fence label.
      # @yieldparam content [String] The untrusted content.
      # @yieldreturn [String] The fenced content.
      # @return [String] The sections, in a fixed order.
      def self.format(evidence, &block)
        conversation = evidence[:conversation]
        said, *rest = SECTIONS.map { |heading, label, key, note| [heading, section_body(label, evidence[key].to_s, note, &block)] }
        said = ['Conversation', conversation_body(conversation, &block)] if conversation
        cut_off_note = conversation ? "#{CUT_OFF_NOTE} Any user messages not shown were never sent." : CUT_OFF_NOTE
        said[1] = "#{cut_off_note}\n\n#{said[1]}" if evidence[:cut_off]
        [said, *rest].map { |heading, body| "## #{heading}\n\n#{body}" }.join("\n\n")
      end

      # Fences a section's content, or explains why there is none.
      #
      # @param label [String] The fence label.
      # @param content [String] The untrusted content.
      # @param empty_note [String] The note for an empty section.
      # @return [String] The section body.
      def self.section_body(label, content, empty_note)
        content.strip.empty? ? "Harness note: #{empty_note}" : yield(label, content)
      end
      private_class_method :section_body

      # Labels every message with its turn and speaker. Each message has its own fence
      # and the label stays outside, so an agent cannot fake a user turn.
      #
      # @param conversation [Array<Hash>] Messages with :turn, :speaker and :text.
      # @return [String] The section body.
      def self.conversation_body(conversation)
        conversation.map do |message|
          speaker = message[:speaker]
          "### Turn #{message[:turn]}: #{speaker.capitalize}\n\n#{yield("#{speaker.upcase}_MESSAGE", message[:text])}"
        end.join("\n\n")
      end
      private_class_method :conversation_body
    end
  end
end
