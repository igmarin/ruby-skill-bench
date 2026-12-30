# frozen_string_literal: true

require 'test_helper'
require 'fileutils'
require 'open3'
require 'rbconfig'
require 'tmpdir'

# Runs the offline commands of the README Quickstart as they are written there,
# with the skill, task and criteria from the guide it links to.
class ReadmeQuickstartTest < Minitest::Test
  ROOT = File.expand_path('..', __dir__)
  README = File.read(File.join(ROOT, 'README.md'), encoding: 'UTF-8')
  GUIDE_PATH = 'docs/first-eval-guide.md'
  GUIDE = File.read(File.join(ROOT, GUIDE_PATH), encoding: 'UTF-8')
  VALIDATE = 'skill-bench validate --criteria evals/user-registration/criteria.json'

  def setup
    @tmp_dir = Dir.mktmpdir('readme_quickstart')
    @work_dir, @home_dir, @bin_dir = %w[work home bin].map { |name| File.join(@tmp_dir, name) }
    FileUtils.mkdir_p([@work_dir, @home_dir, @bin_dir])
    shim = File.join(@bin_dir, 'skill-bench')
    File.write(shim, %(#!/bin/sh\nexec "#{RbConfig.ruby}" "#{ROOT}/bin/skill-bench" "$@"\n))
    File.chmod(0o755, shim)
  end

  def teardown
    FileUtils.rm_rf(@tmp_dir)
  end

  def test_the_path_starts_with_the_install_and_ends_with_a_real_provider
    assert_includes blocks(step(1), 'bash').join, 'gem install ruby-skill-bench'
    assert_includes blocks(step(5), 'bash').join, 'skill-bench init --openai --force'
  end

  def test_the_offline_steps_print_the_output_that_the_readme_shows
    sample = blocks(step(4), 'text').first

    refute_nil sample, 'Step 4 shows no sample output'

    output, status = run_script(*project_commands, *blocks(step(4), 'bash'))

    assert_equal 1, status.exitstatus, output
    assert_includes output, sample
    assert_operator output.index('=== WHAT WENT WELL ==='), :>, output.index('VERDICT:'), output
  end

  def test_the_linked_skill_task_and_criteria_pass_validate
    assert_includes step(3), "](#{GUIDE_PATH}#"

    output, status = run_script(*project_commands, VALIDATE)

    assert_equal 0, status.exitstatus, output
    assert_includes output, 'All checks passed.'
  end

  private

  # README step 2, then the files that step 3 tells the reader to paste.
  def project_commands
    pasted = blocks(GUIDE, 'bash').select { |block| block.start_with?('cat >') }

    assert_equal 3, pasted.size, 'The guide should have one block each for the skill, task and criteria'

    blocks(step(2), 'bash') + pasted
  end

  def step(number)
    text = README[/^### #{number}\. .*?(?=^\#{2,3} |\z)/m]

    refute_nil text, "The README has no step #{number}"
    text
  end

  # The closing fence must match the opening one: the skill block contains a nested fence.
  def blocks(markdown, language)
    markdown.scan(/^(`{3,})#{language}\n(.*?)^\1$/m).map(&:last)
  end

  def run_script(*commands)
    path = [@bin_dir, ENV.fetch('PATH')].join(File::PATH_SEPARATOR)
    env = { 'HOME' => @home_dir, 'PATH' => path, 'SKILL_BENCH_HISTORY_FILE' => nil }
    output, status = Open3.capture2e(env, 'bash', '-e', '-c', commands.join("\n"), chdir: @work_dir)
    [output.dup.force_encoding(Encoding::UTF_8), status]
  end
end
