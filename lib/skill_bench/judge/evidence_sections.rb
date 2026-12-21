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
        ['Code Changes (git diff)', 'DIFF', :diff, 'the run left no file changes in the working tree.'],
        ['Files Written Under .git', 'GIT_DIR_FILES', :git_files, 'the run left no files of its own under .git.'],
        ['Tool Log', 'TOOL_LOG', :tool_log, 'the run made no tool calls.']
      ].freeze

      # Note shown when the step limit ended the run.
      CUT_OFF_NOTE = "Harness note: the run was stopped at its step limit. The agent's last message is shown instead of a final one."

      # Formats the sections.
      #
      # @param evidence [Hash] Text under :final_message, :diff, :git_files and :tool_log, plus :cut_off.
      # @yieldparam label [String] The fence label.
      # @yieldparam content [String] The untrusted content.
      # @yieldreturn [String] The fenced content.
      # @return [String] The sections, in a fixed order.
      def self.format(evidence)
        SECTIONS.map do |heading, label, key, empty_note|
          content = evidence[key].to_s
          body = content.strip.empty? ? "Harness note: #{empty_note}" : yield(label, content)
          body = "#{CUT_OFF_NOTE}\n\n#{body}" if key == :final_message && evidence[:cut_off]
          "## #{heading}\n\n#{body}"
        end.join("\n\n")
      end
    end
  end
end
