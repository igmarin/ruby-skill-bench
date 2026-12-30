# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Commands
    class SkillNewTest < Minitest::Test
      def setup
        @original_dir = Dir.pwd
        @tmp_dir = Dir.mktmpdir('skill_new_test')
        Dir.chdir(@tmp_dir)
        FileUtils.mkdir('skills')
      end

      def teardown
        Dir.chdir(@original_dir)
        FileUtils.rm_rf(@tmp_dir)
      end

      def test_run_creates_simple_skill
        SkillNew.run(name: 'my-skill', mode: 'simple')

        assert_path_exists 'skills/my-skill/SKILL.md'
        content = File.read('skills/my-skill/SKILL.md')

        assert_includes content, '# Skill: my-skill'
      end

      def test_run_creates_advanced_skill
        SkillNew.run(name: 'my_skill', mode: 'advanced')

        assert_path_exists 'skills/my_skill/skill.rb'
        content = File.read('skills/my_skill/skill.rb')

        assert_includes content, 'class MySkill'
      end

      def test_run_creates_rails_skill_with_service_object
        SkillNew.run(name: 'my-skill', mode: 'rails', template: 'service_object')

        assert_path_exists 'skills/my-skill/service.rb'
        content = File.read('skills/my-skill/service.rb')

        assert_includes content, 'class MySkill'
      end

      def test_run_creates_rails_skill_with_concern
        SkillNew.run(name: 'my_skill', mode: 'rails', template: 'concern')

        assert_path_exists 'skills/my_skill/concern.rb'
        content = File.read('skills/my_skill/concern.rb')

        assert_includes content, 'module MySkill'
      end

      def test_run_creates_rails_skill_with_active_record_model
        SkillNew.run(name: 'my_skill', mode: 'rails', template: 'active_record_model')

        assert_path_exists 'skills/my_skill/model.rb'
        content = File.read('skills/my_skill/model.rb')

        assert_includes content, 'class MySkill < ApplicationRecord'
      end

      def test_run_raises_on_invalid_mode
        assert_raises(ArgumentError) do
          SkillNew.run(name: 'my-skill', mode: 'invalid')
        end
      end

      def test_simple_skill_template
        template = SkillNew.simple_skill_template('test-skill')

        assert_includes template, '# Skill: test-skill'
        assert_includes template, '## Description'
        assert_includes template, '## Context'
        assert_includes template, '## Workflow'
      end

      def test_advanced_skill_template
        template = SkillNew.advanced_skill_template('snake_case_skill')

        assert_includes template, 'class SnakeCaseSkill'
        assert_includes template, 'frozen_string_literal'
        assert_includes template, 'def call'
      end

      def test_camelize
        assert_equal 'MySkill', SkillNew.camelize('my_skill')
        assert_equal 'MySkill', SkillNew.camelize('my skill')
        assert_equal 'MySkill', SkillNew.camelize('my-skill')
      end

      def test_every_mode_creates_a_skill_that_run_can_resolve
        %w[simple advanced rails].each do |mode|
          SkillNew.run(name: "my-#{mode}", mode: mode)

          skill = Services::SkillResolver.call("my-#{mode}")

          assert_includes Services::ContextLoaderService.call([skill]), "# Skill: my-#{mode}"
        end
      end

      def test_generated_ruby_is_valid_for_a_hyphenated_name
        SkillNew.run(name: 'my-skill', mode: 'advanced')

        content = File.read('skills/my-skill/skill.rb')

        assert_includes content, 'class MySkill'
        assert RubyVM::InstructionSequence.compile(content)
      end

      def test_run_refuses_to_overwrite_and_writes_nothing
        FileUtils.mkdir_p('skills/my-skill')
        File.write('skills/my-skill/service.rb', 'mine')

        error = assert_raises(ArgumentError) { SkillNew.run(name: 'my-skill', mode: 'rails') }

        assert_equal 'skills/my-skill/service.rb already exists. Use --force to overwrite.', error.message
        assert_equal 'mine', File.read('skills/my-skill/service.rb')
        refute_path_exists 'skills/my-skill/SKILL.md'
      end

      def test_run_overwrites_with_force
        2.times { SkillNew.run(name: 'my-skill', mode: 'advanced', force: true) }

        assert_path_exists 'skills/my-skill/skill.rb'
      end

      def test_invalid_mode_or_template_leaves_nothing_behind
        [{ mode: 'invalid' }, { mode: 'rails', template: 'invalid' }].each do |options|
          assert_raises(ArgumentError) { SkillNew.run(name: 'my-skill', **options) }

          refute_path_exists 'skills/my-skill'
        end
      end

      def test_run_refuses_a_name_with_a_dot_dot_segment
        FileUtils.mkdir_p(File.join(@tmp_dir, 'project', 'skills'))
        Dir.chdir(File.join(@tmp_dir, 'project'))

        ['../x', '../../x', 'a/../../x'].each do |name|
          error = assert_raises(ArgumentError) { SkillNew.run(name: name) }

          assert_match(/Invalid name/, error.message)
          assert_match(/\.\./, error.message)
        end

        refute_path_exists File.join(@tmp_dir, 'x')
        refute_path_exists File.join(@tmp_dir, 'project', 'x')
      end

      def test_run_refuses_an_absolute_path_name
        error = assert_raises(ArgumentError) { SkillNew.run(name: '/tmp/x') }

        assert_match(/Invalid name/, error.message)
        refute_path_exists 'skills/tmp'
      end

      def test_run_refuses_an_empty_name
        error = assert_raises(ArgumentError) { SkillNew.run(name: '') }

        assert_match(/Invalid name/, error.message)
        assert_match(/empty/, error.message)
        refute_path_exists 'skills/SKILL.md'
      end

      def test_run_refuses_a_name_with_a_backslash
        error = assert_raises(ArgumentError) { SkillNew.run(name: '..\..\x') }

        assert_match(/Invalid name/, error.message)
        assert_match(/backslash/, error.message)
        refute_path_exists 'skills/..\..\x'
      end

      def test_run_refuses_a_name_with_a_dot_segment
        ['.', './', './.', './x', 'group/.'].each do |name|
          error = assert_raises(ArgumentError) { SkillNew.run(name: name) }

          assert_match(/Invalid name/, error.message, name)
          assert_match(/'\.' or '\.\.'/, error.message, name)
        end

        refute_path_exists 'skills/SKILL.md'
        refute_path_exists 'skills/group'
        refute_path_exists 'skills/x'
      end

      def test_run_creates_a_nested_skill
        SkillNew.run(name: 'group/my-skill')

        assert_path_exists 'skills/group/my-skill/SKILL.md'
      end

      def test_run_accepts_a_name_with_two_dots_inside_it
        SkillNew.run(name: 'v1..2')

        assert_path_exists 'skills/v1..2/SKILL.md'
      end

      def test_run_returns_the_files_it_creates
        assert_equal ['skills/my-simple/SKILL.md'], SkillNew.run(name: 'my-simple')

        assert_equal ['skills/my-advanced/SKILL.md', 'skills/my-advanced/skill.rb'],
                     SkillNew.run(name: 'my-advanced', mode: 'advanced')

        assert_equal ['skills/my-rails/SKILL.md', 'skills/my-rails/service.rb'],
                     SkillNew.run(name: 'my-rails', mode: 'rails')
      end
    end
  end
end
