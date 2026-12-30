# frozen_string_literal: true

require 'test_helper'

module SkillBench
  # Checks that no bundled task asks the agent to run a command that `run_command`
  # always refuses. It does not check that a program is in the sandbox image.
  class BundledTaskCommandsTest < Minitest::Test
    ROOT = File.expand_path('../..', __dir__)
    TASK_PATHS = Dir.glob(%w[evals/**/task.md examples/**/evals/**/task.md], base: ROOT).freeze

    BLOCKED_NAME = Regexp.union(Constants::Tools::DANGEROUS_COMMANDS - Constants::Tools::CONTAINER_ONLY_COMMANDS)
    FENCED_BLOCK = /^[ \t]*```[^\n]*\n(.*?)^[ \t]*```/m
    INLINE_CODE = /`([^`\n]+)`/

    # An argument is required, because tasks also name commands without asking to
    # run them, such as `exec` as a risk to look for. A lone `bash` is not found.
    COMMAND_IN_CODE = /\A(?:\$[ \t]+)?(#{BLOCKED_NAME}[ \t]+\S.*)\z/
    SCRIPT_ANYWHERE = %r{(?<![\w./-])#{BLOCKED_NAME}[ \t]+(?:-\S+[ \t]+)*[\w./-]+\.(?:rb|py|js|sh|pl|php|lua)\b}

    def test_bundled_tasks_do_not_ask_for_blocked_commands
      refute_empty TASK_PATHS

      offenders = TASK_PATHS.flat_map do |path|
        blocked_commands(File.read(File.join(ROOT, path), encoding: 'UTF-8')).map { |command| "#{path}: #{command}" }
      end

      assert_empty offenders, "Bundled tasks ask for commands that are always blocked:\n#{offenders.join("\n")}"
    end

    def test_a_blocked_command_added_to_a_task_is_named
      task = File.read(File.join(ROOT, 'evals/skills/triage-bug/basic/task.md'), encoding: 'UTF-8')

      assert_includes task, 'ruby discount_test.rb'
      assert_empty blocked_commands(task)
      assert_equal ['python3 x.py'], blocked_commands("#{task}\nRun `python3 x.py`.\n")
      assert_equal ['python3 x.py'], blocked_commands("#{task}\nRun python3 x.py first.\n")
      assert_equal ['curl example.com'], blocked_commands("#{task}\n```bash\n$ curl example.com\n```\n")
    end

    private

    def blocked_commands(text)
      fenced_lines = text.scan(FENCED_BLOCK).flatten.flat_map(&:lines)
      inline_code = text.gsub(FENCED_BLOCK, '').scan(INLINE_CODE).flatten
      in_code = (fenced_lines + inline_code).filter_map { |code| code.strip[COMMAND_IN_CODE, 1] }

      (in_code + text.scan(SCRIPT_ANYWHERE)).uniq
    end
  end
end
