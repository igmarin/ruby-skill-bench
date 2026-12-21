# frozen_string_literal: true

require_relative 'skill_blinder'
require_relative 'tool_log_formatter'

module SkillBench
  module Services
    # Formats agent output for evaluation.
    class OutputFormatter
      # Formats agent output for evaluation.
      #
      # @param agent_result [Hash] The agent result containing the output
      # @param blinder [SkillBench::Services::SkillBlinder] Hides the skill's identity from the judge
      # @return [String, Hash] Evidence for {Judge::EvidenceSections}, or the plain output when the run has no evidence
      def self.call(agent_result, blinder = SkillBlinder.new)
        new(agent_result, blinder).call
      end

      # @param agent_result [Hash] The agent result containing the output
      # @param blinder [SkillBench::Services::SkillBlinder] Hides the skill's identity from the judge
      def initialize(agent_result, blinder = SkillBlinder.new)
        @agent_result = agent_result
        @blinder = blinder
      end

      # Formats agent output for evaluation.
      #
      # @return [String, Hash] The evidence, or the plain output when the run has no evidence
      def call
        evidence = @agent_result[:evidence]
        return @agent_result[:result].to_s unless evidence

        entries = Array(@agent_result[:iterations]).flat_map do |iteration|
          (iteration[:tool_log] || []).map { |entry| entry.merge(turn: iteration[:turn]) }
        end
        evidence.merge(
          git_files: format_git_files(evidence[:git_files]),
          tool_log: ToolLogFormatter.format(entries, @blinder),
          cut_off: @agent_result[:status] == :cut_off
        )
      end

      private

      # Formats the files the agent left under .git.
      #
      # @param git_files [Hash] :files (each with :path and :content) and the :omitted count
      # @return [String] The files, or an empty string when there are none
      def format_git_files(git_files)
        blocks = git_files[:files].map do |file|
          path = @blinder.neutralize(".git/#{file[:path]}").gsub(/[[:cntrl:]]+/, ' ')
          "--- #{path} ---\n#{file[:content]}"
        end
        omitted = git_files[:omitted]
        blocks << "(#{omitted} files not shown)" if omitted.positive?
        blocks.join("\n\n")
      end
    end
  end
end
