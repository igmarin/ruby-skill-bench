# frozen_string_literal: true

require 'pathname'
require_relative '../execution/context_hydrator'
require_relative '../execution/source_path_resolver'

module SkillBench
  module Services
    # Builds system prompts for baseline and context agent runs.
    #
    # The context prompt is the baseline prompt plus a skill section, so the
    # measured delta reflects the skill and nothing else.
    class PromptBuilderService
      # Role and tool instructions shared by both agents.
      BASE_INSTRUCTIONS = <<~PROMPT
        You are an expert software engineer. Read the task and complete it.
        Use the tools provided as needed, and change files only if the task calls for it.
        Then give your result and explain what you did.
      PROMPT

      # Builds the baseline system prompt (no skill context).
      #
      # @param evaluation [SkillBench::Models::Eval] The eval being run
      # @return [String] The baseline system prompt
      def self.build_baseline(evaluation)
        new.build_baseline(evaluation)
      end

      # Builds the context system prompt: the baseline prompt plus the skill section.
      #
      # @param evaluation [SkillBench::Models::Eval] The eval being run
      # @param skills [Array<SkillBench::Models::Skill>] Resolved skills
      # @param skill_context [String] The combined skill context from SKILL.md files
      # @param baseline_prompt [String] The prompt from {.build_baseline}, passed in so `source/` is read once
      # @return [String] The context system prompt
      def self.build_context(evaluation, skills, skill_context, baseline_prompt)
        new.build_context(evaluation, skills, skill_context, baseline_prompt)
      end

      # Builds the baseline system prompt (no skill context).
      #
      # For `skill_bundle_xml` context mode, inlines the eval's `source/` files.
      #
      # @param evaluation [SkillBench::Models::Eval] The eval being run
      # @return [String] The baseline system prompt
      def build_baseline(evaluation)
        BASE_INSTRUCTIONS + section('## Source Code', inline_files(eval_source_path(evaluation)))
      end

      # Builds the context system prompt: the baseline prompt plus the skill section.
      #
      # For `skill_bundle_xml` context mode without a `source/` directory, the
      # directory inferred from the eval path is inlined too. It holds the skill
      # itself, so it belongs to the skill section and never reaches the baseline.
      #
      # @param evaluation [SkillBench::Models::Eval] The eval being run
      # @param _skills [Array<SkillBench::Models::Skill>] Resolved skills (unused in current implementation)
      # @param skill_context [String] The combined skill context from SKILL.md files
      # @param baseline_prompt [String] The prompt from {.build_baseline}, passed in so `source/` is read once
      # @return [String] The context system prompt
      def build_context(evaluation, _skills, skill_context, baseline_prompt)
        baseline_prompt +
          section('## Skill Instructions', skill_context) +
          section('### Skill Files', inline_files(inferred_skill_path(evaluation)))
      end

      private

      # Formats a prompt section, or nothing when there is no content.
      #
      # @param heading [String] The markdown heading
      # @param content [String] The section body
      # @return [String] The formatted section, or an empty string
      def section(heading, content)
        content.empty? ? '' : "\n#{heading}\n#{content}\n"
      end

      # Checks whether the eval asks for files to be inlined.
      #
      # @param evaluation [SkillBench::Models::Eval] The eval being run
      # @return [Boolean] true in `skill_bundle_xml` context mode
      def skill_bundle?(evaluation)
        evaluation.metadata['context_mode'] == 'skill_bundle_xml'
      end

      # Inlines the files of a directory. Warns on stderr about files that are left out.
      #
      # @param path [String, nil] The directory to inline
      # @return [String] The files as XML, or an empty string if unavailable
      def inline_files(path)
        return '' unless path

        result = Execution::ContextHydrator.call(source_path: path, base_path: Pathname.new(Dir.pwd))
        response = result[:response]
        left_out = result[:success] ? Array(response[:skipped]).join(', ') : response.dig(:error, :message)
        warn "Warning: files in #{path} were left out of the prompt: #{left_out}" unless left_out.empty?

        result[:success] ? response[:context] : ''
      end

      # Finds the eval's own `source/` directory.
      #
      # @param evaluation [SkillBench::Models::Eval] The eval being run
      # @return [String, nil] The directory, or nil if not found or not inlined
      def eval_source_path(evaluation)
        return unless skill_bundle?(evaluation)

        path = File.join(evaluation.path, 'source')
        path if Dir.exist?(path)
      end

      # Infers the skill or workflow directory from the eval path, for evals
      # without their own `source/` directory.
      #
      # @param evaluation [SkillBench::Models::Eval] The eval being run
      # @return [String, nil] The directory, or nil if not found or not inlined
      def inferred_skill_path(evaluation)
        return if !skill_bundle?(evaluation) || eval_source_path(evaluation)

        inferred = Execution::SourcePathResolver.call(
          eval_folder_path: evaluation.path.to_s,
          skill_sources: SkillBench::Config.skill_sources || {}
        )
        inferred if inferred && Dir.exist?(inferred)
      end
    end
  end
end
