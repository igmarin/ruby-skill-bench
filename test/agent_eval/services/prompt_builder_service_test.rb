# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Services
    class PromptBuilderServiceTest < Minitest::Test
      def setup
        @tmp_dir = Dir.mktmpdir('prompt_builder_test')
        @evaluation = Struct.new(:task, :metadata, :path).new('Test task', {}, '/path/to/eval')
        @skills = [Struct.new(:name, :path).new('test-skill', '/path/to/skill')]
      end

      def teardown
        FileUtils.rm_rf(@tmp_dir) if @tmp_dir && Dir.exist?(@tmp_dir)
      end

      def test_shared_instructions_do_not_assume_rails_or_a_code_change
        result = PromptBuilderService.build_baseline(@evaluation)

        assert_includes result, 'Read the task'
        assert_includes result, 'tools provided'
        assert_includes result, 'only if the task calls for it'
        refute_match(/rails|ruby|skill/i, result)
      end

      def test_context_prompt_is_the_baseline_prompt_plus_the_skill_section
        baseline = PromptBuilderService.build_baseline(@evaluation)
        context = PromptBuilderService.build_context(@evaluation, @skills, 'Skill instructions here', baseline)

        assert_only_skill_section_added(baseline, context, 'Skill instructions here')
      end

      def test_both_prompts_inline_the_eval_source_files
        in_skill_bundle_eval do |evaluation|
          FileUtils.mkpath(File.join(evaluation.path, 'source'))
          File.write(File.join(evaluation.path, 'source', 'app.rb'), 'SOURCE_SENTINEL')

          baseline = PromptBuilderService.build_baseline(evaluation)
          context = PromptBuilderService.build_context(evaluation, @skills, 'Skill instructions', baseline)

          assert_includes baseline, 'SOURCE_SENTINEL'
          assert_only_skill_section_added(baseline, context, 'Skill instructions')
        end
      end

      def test_inferred_skill_directory_is_inlined_for_the_context_agent_only
        in_skill_bundle_eval do |evaluation|
          FileUtils.mkpath('skills/test-skill')
          File.write('skills/test-skill/helper.rb', 'SKILL_SENTINEL')

          baseline = PromptBuilderService.build_baseline(evaluation)
          context = PromptBuilderService.build_context(evaluation, @skills, 'Skill instructions', baseline)

          refute_includes baseline, 'SKILL_SENTINEL'
          assert_includes context, 'SKILL_SENTINEL'
          assert_operator context.index('## Skill Instructions'), :<, context.index('SKILL_SENTINEL')
          assert context.start_with?(baseline)
        end
      end

      def test_warns_when_the_source_directory_is_outside_the_project
        FileUtils.mkpath(File.join(@tmp_dir, 'eval', 'source'))
        FileUtils.mkpath(File.join(@tmp_dir, 'project'))
        File.write(File.join(@tmp_dir, 'eval', 'source', 'app.rb'), 'SOURCE_SENTINEL')
        evaluation = @evaluation.class.new('Test task', { 'context_mode' => 'skill_bundle_xml' }, '../eval')

        Dir.chdir(File.join(@tmp_dir, 'project')) do
          prompt = nil
          out, err = capture_io { prompt = PromptBuilderService.build_baseline(evaluation) }

          refute_includes prompt, 'SOURCE_SENTINEL'
          assert_empty out
          assert_match(%r{^Warning: files in ../eval/source were left out of the prompt: .* is outside the project directory}, err)
        end
      end

      def test_warns_about_each_skipped_file
        in_skill_bundle_eval do |evaluation|
          source = File.join(evaluation.path, 'source')
          FileUtils.mkpath(source)
          File.write(File.join(source, 'app.rb'), 'code')

          assert_silent { PromptBuilderService.build_baseline(evaluation) }

          File.write(File.join(source, 'large.rb'), 'x' * 50_001)
          _, err = capture_io { PromptBuilderService.build_baseline(evaluation) }

          assert_equal "Warning: files in #{source} were left out of the prompt: large.rb (over 50000 bytes)\n", err
        end
      end

      def test_build_context_with_skill_bundle_xml_and_source
        @evaluation = Struct.new(:task, :metadata, :path).new(
          'Test task',
          { 'context_mode' => 'skill_bundle_xml' },
          @tmp_dir
        )
        skill_context = 'Skill instructions'

        source_dir = File.join(@evaluation.path, 'source')
        FileUtils.mkpath(source_dir)
        File.write(File.join(source_dir, 'app.rb'), 'code')

        SkillBench::Execution::ContextHydrator.stubs(:call).returns(
          success: true,
          response: { context: '<agent_context>code</agent_context>' }
        )

        baseline = PromptBuilderService.build_baseline(@evaluation)
        result = PromptBuilderService.build_context(@evaluation, @skills, skill_context, baseline)

        assert_includes result, 'Skill Instructions'
        assert_includes result, skill_context
        assert_includes result, 'Source Code'
        assert_includes result, '<agent_context>code</agent_context>'

        FileUtils.rm_rf(source_dir)
      end

      def test_build_context_falls_back_to_skill_md_when_source_missing
        @evaluation = Struct.new(:task, :metadata, :path).new(
          'Test task',
          { 'context_mode' => 'skill_bundle_xml' },
          '/path/to/eval'
        )
        skill_context = 'Skill instructions'

        SkillBench::Execution::ContextHydrator.stubs(:call).never

        baseline = PromptBuilderService.build_baseline(@evaluation)
        result = PromptBuilderService.build_context(@evaluation, @skills, skill_context, baseline)

        assert_only_skill_section_added(baseline, result, skill_context)
      end

      def test_build_context_falls_back_when_hydrator_fails
        @evaluation = Struct.new(:task, :metadata, :path).new(
          'Test task',
          { 'context_mode' => 'skill_bundle_xml' },
          @tmp_dir
        )
        skill_context = 'Skill instructions'

        source_dir = File.join(@evaluation.path, 'source')
        FileUtils.mkpath(source_dir)

        SkillBench::Execution::ContextHydrator.stubs(:call).returns(
          success: false,
          response: { error: { message: 'boom' } }
        )

        baseline = nil
        _, err = capture_io { baseline = PromptBuilderService.build_baseline(@evaluation) }
        result = PromptBuilderService.build_context(@evaluation, @skills, skill_context, baseline)

        assert_includes err, 'boom'
        assert_only_skill_section_added(baseline, result, skill_context)

        FileUtils.rm_rf(source_dir)
      end

      private

      # Asserts that the context prompt adds nothing but the skill section.
      def assert_only_skill_section_added(baseline, context, skill_context)
        assert_equal "#{baseline}\n## Skill Instructions\n#{skill_context}\n", context
      end

      # Yields a skill_bundle_xml eval inside a scratch working directory.
      def in_skill_bundle_eval
        Dir.chdir(@tmp_dir) do
          path = 'evals/skills/test-skill/scenario'
          FileUtils.mkpath(path)
          yield @evaluation.class.new('Test task', { 'context_mode' => 'skill_bundle_xml' }, path)
        end
      end
    end
  end
end
