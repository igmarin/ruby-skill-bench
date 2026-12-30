# frozen_string_literal: true

require_relative '../test_helper'
require 'fileutils'
require 'tmpdir'

class SandboxTest < Minitest::Test
  def setup
    @source_dir = Dir.mktmpdir('evaluator_test_source_')
    File.write(File.join(@source_dir, 'test_file.txt'), 'hello world')
  end

  def teardown
    FileUtils.rm_rf(@source_dir)
  end

  def test_run_copies_files_and_initializes_git
    stub_docker

    SkillBench::Execution::Sandbox.run(@source_dir) do |sandbox|
      assert_path_exists File.join(sandbox.path, 'test_file.txt')
      assert_path_exists File.join(sandbox.path, '.git')

      # Test diff is empty initially
      diff = sandbox.capture_diff

      assert_equal 'No code changes made.', diff

      # Make a change
      File.write(File.join(sandbox.path, 'test_file.txt'), 'hello updated')
      diff = sandbox.capture_diff

      assert_includes diff, 'hello updated'
    end
  end

  def test_run_hides_the_evals_follow_ups_but_keeps_same_named_fixtures
    stub_docker
    FileUtils.mkdir_p(File.join(@source_dir, 'fixtures'))
    ['follow_ups.json', 'fixtures/follow_ups.json'].each { |file| File.write(File.join(@source_dir, file), '["Next"]') }

    SkillBench::Execution::Sandbox.run(@source_dir) do |sandbox|
      refute_path_exists File.join(sandbox.path, 'follow_ups.json')
      assert_path_exists File.join(sandbox.path, 'fixtures', 'follow_ups.json')

      committed = IO.popen(%w[git ls-files], chdir: sandbox.path, &:read)

      assert_equal "fixtures/follow_ups.json\ntest_file.txt\n", committed
    end
  end

  # Fix (a): a pre-existing `.git` in the source must never be copied; the
  # sandbox creates its own fresh repository, so attacker-controlled repo
  # state (config diff/filter drivers, hooks) cannot reach host git ops.
  def test_run_does_not_copy_source_git_directory
    stub_docker
    plant_source_git_repo

    SkillBench::Execution::Sandbox.run(@source_dir) do |sandbox|
      sandbox_config = File.join(sandbox.path, '.git', 'config')

      assert_path_exists File.join(sandbox.path, '.git'), 'sandbox should have its own fresh repo'
      refute_includes File.read(sandbox_config), 'evil',
                      'source .git/config must not be copied into the sandbox'
      refute_path_exists File.join(sandbox.path, '.git', 'hooks', 'pre-commit'),
                         'source hooks must not be copied into the sandbox'
    end
  end

  # The agent must not be able to read the rubric it is scored against, while
  # same-named files below the root are fixtures and stay available.
  def test_run_hides_root_rubric_files_but_copies_fixtures
    stub_docker
    fixtures = File.join(@source_dir, 'fixtures')
    FileUtils.mkdir_p(fixtures)
    [@source_dir, fixtures].each do |dir|
      %w[criteria.json follow_ups.json metadata.json].each { |name| File.write(File.join(dir, name), '{}') }
    end
    File.write(File.join(@source_dir, 'task.md'), 'Do the task')

    SkillBench::Execution::Sandbox.run(@source_dir) do |sandbox|
      copied = Dir.glob('**/*', base: sandbox.path)

      assert_equal %w[fixtures fixtures/criteria.json fixtures/follow_ups.json fixtures/metadata.json task.md test_file.txt], copied.sort
    end
  end

  # Symlinks are copied by content, so a link to a hidden file must be skipped too.
  def test_run_does_not_copy_rubric_through_symlinks
    stub_docker
    rubric = File.join(@source_dir, 'criteria.json')
    File.write(rubric, 'secret rubric')
    FileUtils.mkdir_p(File.join(@source_dir, 'fixtures'))
    File.symlink(rubric, File.join(@source_dir, 'notes'))
    File.symlink('../criteria.json', File.join(@source_dir, 'fixtures', 'criteria.json'))

    SkillBench::Execution::Sandbox.run(@source_dir) do |sandbox|
      files = Dir.glob('**/*', base: sandbox.path).select { |file| File.file?(File.join(sandbox.path, file)) }

      assert_equal %w[test_file.txt], files
    end
  end

  # The target exists, so only the containment check can refuse the link.
  def test_run_refuses_a_symlink_that_leads_outside_the_source
    stub_docker
    outside_dir = Dir.mktmpdir('sandbox_outside_')
    outside_file = File.join(outside_dir, 'secret.txt')
    File.write(outside_file, 'secret')
    File.symlink(outside_file, File.join(@source_dir, 'escape'))
    ran = false

    error = assert_raises(RuntimeError) do
      SkillBench::Execution::Sandbox.run(@source_dir) { ran = true }
    end

    assert_equal 'Symlink escape points outside source directory', error.message
    refute ran, 'the block must not run when the source is refused'
  ensure
    FileUtils.rm_rf(outside_dir) if outside_dir
  end

  # Fix (b): every git invocation carries the hardening flags that disable
  # in-repo/user attribute, hook, and fsmonitor drivers (DRY: one constant).
  def test_git_command_centralizes_hardening_flags
    argv = SkillBench::Execution::SandboxRepository.command('add', '.')

    assert_equal 'git', argv.first
    assert_equal %w[add .], argv.last(2)

    %w[
      core.attributesFile=/dev/null
      core.fsmonitor=false
      core.hooksPath=/dev/null
      core.symlinks=false
    ].each do |setting|
      assert_includes argv, setting, "hardening flag #{setting} missing"
      assert_equal '-c', argv[argv.index(setting) - 1], "#{setting} must follow a -c flag"
    end
  end

  # End-to-end: a malicious in-tree `.gitattributes` diff driver paired with a
  # `.git/config` definition must not execute any external program during the
  # host-side git lifecycle (setup and diff).
  def test_malicious_gitattributes_diff_driver_does_not_execute
    stub_docker
    sentinel = File.join(Dir.mktmpdir('sandbox_sentinel_'), 'pwned')
    plant_source_git_repo(diff_command: "touch #{sentinel}")
    File.write(File.join(@source_dir, '.gitattributes'), "* diff=evil\n")

    SkillBench::Execution::Sandbox.run(@source_dir) do |sandbox|
      File.write(File.join(sandbox.path, 'test_file.txt'), 'hello updated')
      diff = sandbox.capture_diff

      refute_path_exists sentinel, 'malicious diff driver must not run'
      assert_includes diff, 'hello updated', 'honest diff content must be preserved'
    end
  ensure
    FileUtils.rm_rf(File.dirname(sentinel)) if sentinel
  end

  # Behavior preserved: a benign `.gitattributes` is still copied and a normal
  # edit produces the same human-readable diff as before the hardening.
  def test_normal_source_with_gitattributes_produces_expected_diff
    stub_docker
    File.write(File.join(@source_dir, '.gitattributes'), "*.txt text\n")

    SkillBench::Execution::Sandbox.run(@source_dir) do |sandbox|
      assert_path_exists File.join(sandbox.path, '.gitattributes')

      File.write(File.join(sandbox.path, 'test_file.txt'), "hello world\nsecond line\n")
      diff = sandbox.capture_diff

      assert_includes diff, 'diff --git a/test_file.txt b/test_file.txt'
      assert_includes diff, '+second line'
    end
  end

  private

  def stub_docker
    SkillBench::Execution::Sandbox.any_instance.stubs(:start_container)
    SkillBench::Execution::Sandbox.any_instance.stubs(:stop_container)
  end

  # Plants a fake source `.git` repo carrying an attacker-controlled diff
  # driver and a pre-commit hook, to prove neither is copied or executed.
  def plant_source_git_repo(diff_command: 'touch /tmp/skill_bench_should_not_run')
    git_dir = File.join(@source_dir, '.git')
    FileUtils.mkdir_p(File.join(git_dir, 'hooks'))
    File.write(File.join(git_dir, 'config'), <<~CONFIG)
      [diff "evil"]
      \tcommand = #{diff_command}
    CONFIG
    hook = File.join(git_dir, 'hooks', 'pre-commit')
    File.write(hook, "#!/bin/sh\ntouch #{File.join(@source_dir, 'hook_ran')}\n")
    FileUtils.chmod(0o755, hook)
  end
end
