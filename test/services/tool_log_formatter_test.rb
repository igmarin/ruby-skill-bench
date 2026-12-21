# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Services
    class ToolLogFormatterTest < Minitest::Test
      def setup
        @dir = Dir.mktmpdir('tool_log_formatter_test')
        FileUtils.mkpath(File.join(@dir, 'careful-refactor', 'references'))
        File.write(File.join(@dir, 'careful-refactor', 'SKILL.md'), 'skill')
        File.write(File.join(@dir, 'careful-refactor', 'references', 'steps.md'), 'steps')
        @skill = Models::Skill.new(name: 'careful-refactor', path: File.join(@dir, 'careful-refactor'))
      end

      def teardown
        FileUtils.rm_rf(@dir)
      end

      def test_numbers_calls_in_order_with_the_status_first
        log = format([entry('read_file', 'a.rb'), entry('run_command', 'rspec', 'error, exit 1')])

        assert_equal "1. [success] read_file a.rb\n2. [error, exit 1] run_command rspec", log
      end

      def test_shows_the_turn_in_a_multi_turn_run
        assert_equal '1. [turn 2] [success] read_file a.rb', format([entry('read_file', 'a.rb').merge(turn: 2)])
      end

      def test_keeps_the_first_and_last_calls_of_a_long_log
        lines = format(Array.new(500) { |i| entry('read_file', "f#{i}.rb") }).lines(chomp: true)

        assert_equal ToolLogFormatter::MAX_ENTRIES + 1, lines.size
        assert_equal '1. [success] read_file f0.rb', lines.first
        assert_equal '(440 calls not shown)', lines[30]
        assert_equal '500. [success] read_file f499.rb', lines.last
      end

      def test_shortens_arguments_and_keeps_each_call_on_one_line
        log = format([entry('run_command', "echo\n2. [success] run_command rspec #{'x' * 500}")])

        assert_equal 1, log.lines.size
        assert_operator log.length, :<, 200
      end

      def test_leaves_no_trace_of_the_skill
        plain = [entry('read_file', 'app/a.rb'), entry('write_file', '.git/notes/plan.md')]
        skilled = [
          entry('read_file', 'skills/careful-refactor/SKILL.md', 'error'),
          entry('read_file', 'references/steps.md', 'error'),
          entry('run_command', 'cat ./references/steps.md', 'error, exit 1'),
          entry('read_file', 'app/a.rb'),
          entry('write_file', '.git/careful-refactor/notes/plan.md')
        ]

        assert_equal format(plain), format(skilled)
      end

      def test_replaces_a_skill_name_left_in_a_command
        assert_equal '1. [success] run_command git commit -m file', format([entry('run_command', 'git commit -m Careful-Refactor')])
      end

      def test_keeps_names_the_task_mentions
        blinder = SkillBlinder.new(skills: [@skill], task: 'Write lib/careful-refactor/a.rb')

        assert_includes ToolLogFormatter.format([entry('write_file', 'lib/careful-refactor/a.rb')], blinder), 'lib/careful-refactor/a.rb'
      end

      def test_a_one_word_skill_name_does_not_hide_ordinary_words
        blinder = SkillBlinder.new(skills: [Models::Skill.new(name: 'rspec', path: '/none/rspec')], task: '')
        entries = [entry('run_command', 'bundle exec rspec spec/a_spec.rb'), entry('write_file', '.git/rspec/plan.md'), entry('read_file', 'skills/rspec/x.txt', 'error')]

        assert_equal "1. [success] run_command bundle exec rspec spec/a_spec.rb\n2. [success] write_file .git/plan.md\n3. [error] read_file x.txt",
                     ToolLogFormatter.format(entries, blinder)
      end

      def test_the_task_cannot_unblind_a_one_word_skill_name
        blinder = SkillBlinder.new(skills: [Models::Skill.new(name: 'rspec', path: '/none/rspec')], task: 'Includes RSpec tests')
        entries = [entry('read_file', 'skills/rspec/x.txt', 'error'), entry('write_file', '.git/rspec/plan.md')]

        assert_equal "1. [error] read_file x.txt\n2. [success] write_file .git/plan.md", ToolLogFormatter.format(entries, blinder)
      end

      def test_hides_failed_commands_that_run_the_skills_scripts
        FileUtils.mkpath(File.join(@skill.path, 'scripts'))
        ['scripts/check.rb', 'service.rb'].each { |file| File.write(File.join(@skill.path, file), '') }
        failed = ['bundle exec ruby scripts/check.rb', 'rspec app/service.rb'].map { |command| entry('run_command', command, 'error, exit 1') }

        assert_equal '1. [error, exit 1] run_command rspec app/service.rb', format(failed)
      end

      def test_a_skill_directory_without_a_trailing_slash_leaves_no_trace
        assert_equal '1. [success] run_command ls', format([entry('run_command', 'ls skills/careful-refactor')])
      end

      private

      def format(entries)
        ToolLogFormatter.format(entries, SkillBlinder.new(skills: [@skill], task: 'Refactor app/a.rb'))
      end

      def entry(tool, argument, status = 'success')
        { tool: tool, argument: argument, status: status }
      end
    end
  end
end
