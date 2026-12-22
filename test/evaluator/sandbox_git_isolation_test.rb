# frozen_string_literal: true

require 'test_helper'

module SkillBench
  # The agent controls every file in the sandbox, including its `.git`. Nothing
  # it writes there may run a program on the host or reach files outside.
  class SandboxGitIsolationTest < Minitest::Test
    def setup
      @root = Dir.mktmpdir('sandbox_git_isolation')
      @source = File.join(@root, 'source')
      @marker = File.join(@root, 'marker')
      write(@source, 'app.rb', "puts 1\n")
      write(@source, 'old.rb', "puts 0\n")
      @script = write(@root, 'program.sh', "#!/bin/sh\ntouch '#{@marker}'\ncat\n")
      FileUtils.chmod(0o755, @script)
      Execution::Sandbox.any_instance.stubs(:docker_available?).returns(false)
    end

    def teardown
      FileUtils.rm_rf(@root)
    end

    {
      'clean filter' => ["[filter \"x\"]\n\tclean = %s\n", "* filter=x\n"],
      'process filter' => ["[filter \"x\"]\n\tprocess = %s\n", "* filter=x\n"],
      'external diff' => ["[diff]\n\texternal = %s\n", nil],
      'diff driver' => ["[diff \"x\"]\n\tcommand = %s\n", "* diff=x\n"],
      'textconv' => ["[diff \"x\"]\n\ttextconv = %s\n", "* diff=x\n"],
      'fsmonitor' => ["[core]\n\tfsmonitor = %s\n", nil]
    }.each do |name, (config, attributes)|
      define_method("test_agent_config_cannot_run_a_program_through_#{name.tr(' ', '_')}") do
        assert_no_program_runs do |sandbox|
          append(sandbox.path, '.git/config', format(config, @script))
          write(sandbox.path, '.gitattributes', attributes) if attributes
        end
      end
    end

    def test_attributes_inside_the_git_directory_cannot_run_a_program
      assert_no_program_runs do |sandbox|
        append(sandbox.path, '.git/config', filter_config)
        write(sandbox.path, '.git/info/attributes', "* filter=x\n")
      end
    end

    def test_an_included_config_cannot_run_a_program
      assert_no_program_runs do |sandbox|
        append(sandbox.path, '.git/config', "[include]\n\tpath = ../extra\n")
        write(sandbox.path, 'extra', filter_config)
        write(sandbox.path, '.gitattributes', "* filter=x\n")
      end
    end

    def test_a_redirected_common_directory_cannot_run_a_program
      assert_no_program_runs do |sandbox|
        FileUtils.cp_r(File.join(sandbox.path, '.git'), File.join(sandbox.path, 'common'))
        append(sandbox.path, 'common/config', filter_config)
        write(sandbox.path, '.git/commondir', "../common\n")
        write(sandbox.path, '.gitattributes', "* filter=x\n")
      end
    end

    def test_a_git_file_or_symlink_cannot_redirect_the_repository
      %i[file symlink].each do |kind|
        assert_no_program_runs do |sandbox|
          git_dir = File.join(sandbox.path, '.git')
          FileUtils.mv(git_dir, File.join(sandbox.path, 'moved'))
          append(sandbox.path, 'moved/config', filter_config)
          write(sandbox.path, '.gitattributes', "* filter=x\n")
          kind == :file ? File.write(git_dir, "gitdir: moved\n") : File.symlink('moved', git_dir)
        end
      end
    end

    # A nested repository enters the index as a submodule, whose status a later
    # command may read by starting git inside it.
    def test_a_nested_repository_cannot_run_a_program
      assert_no_program_runs(captures: 2) do |sandbox|
        nested = File.join(sandbox.path, 'nested')
        write(nested, 'a.txt', "a\n")
        git(nested, 'init', '--quiet')
        git(nested, 'add', '.')
        git(nested, '-c', 'user.name=n', '-c', 'user.email=n@example.com', 'commit', '--quiet', '-m', 'nested')
        append(nested, '.git/config', "#{filter_config}[core]\n\tfsmonitor = #{@script}\n")
        write(nested, '.gitattributes', "* filter=x\n")
        write(nested, 'a.txt', "changed\n")
      end
    end

    def test_the_diff_never_contains_files_from_outside_the_sandbox
      outside = File.join(@root, 'outside')
      write(outside, 'secret.txt', 'HOST SECRET')

      in_sandbox do |sandbox|
        append(sandbox.path, '.git/config', "[core]\n\tworktree = #{outside}\n")

        refute_includes sandbox.capture_diff, 'HOST SECRET'
      end
    end

    # Holds on every disk; on a case-insensitive one git would use the directory.
    def test_no_spelling_of_the_git_directory_is_copied
      write(@source, '.GIT/config', filter_config)
      write(@source, 'sub/.Git/config', filter_config)
      write(@source, 'sub/kept.txt', 'kept')
      write(@source, '.gitattributes', "* filter=x\n")

      in_sandbox do |sandbox|
        refute_path_exists @marker
        refute_includes Dir.children(File.join(sandbox.path, 'sub')).map(&:downcase), '.git'
        assert_equal ['.git'], Dir.children(sandbox.path).grep(/\A\.git\z/i)
      end
    end

    def test_inherited_git_variables_do_not_reach_another_repository
      victim = File.join(@root, 'victim')
      write(victim, 'mine.txt', 'mine')
      git(victim, 'init', '--quiet')
      git(victim, 'add', '.')
      git(victim, '-c', 'user.name=v', '-c', 'user.email=v@example.com', 'commit', '--quiet', '-m', 'mine')
      before = snapshot(victim)
      git_dir = File.join(victim, '.git')

      with_env('GIT_DIR' => git_dir, 'GIT_INDEX_FILE' => File.join(git_dir, 'index'), 'GIT_WORK_TREE' => victim) do
        in_sandbox do |sandbox|
          write(sandbox.path, 'app.rb', "puts 2\n")

          assert_includes sandbox.capture_diff, '+puts 2'
        end
      end

      assert_equal before, snapshot(victim)
    end

    def test_the_users_git_configuration_is_not_used
      write(@root, '.gitconfig', filter_config)
      write(@root, '.config/git/ignore', "app.rb\n")
      write(@source, '.gitattributes', "* filter=x\n")

      with_env('HOME' => @root, 'XDG_CONFIG_HOME' => nil) { assert_no_program_runs }
    end

    def test_setup_refuses_a_source_that_brought_a_git_directory
      write(@source, '.git/config', '')

      error = assert_raises(RuntimeError) { Execution::SandboxRepository.new(@source, @root).setup }

      assert_includes error.message, 'git directory'
    end

    def test_copies_file_names_that_are_not_valid_utf8
      write(@source, "caf\xE9.txt", 'x')

      in_sandbox { |sandbox| assert_equal 4, Dir.children(sandbox.path).size }
    rescue Errno::EILSEQ
      skip 'This file system only takes UTF-8 names'
    end

    def test_the_diff_is_utf8_in_any_locale
      saved = Encoding.default_external
      silence_warnings { Encoding.default_external = Encoding::US_ASCII }
      in_sandbox do |sandbox|
        write(sandbox.path, 'app.rb', "caf\u00E9\n")

        assert_includes sandbox.capture_diff, "+caf\u00E9"
      end
    ensure
      silence_warnings { Encoding.default_external = saved }
    end

    def test_agent_runner_returns_the_diff
      Agent::ReactAgent.stubs(:call).with do |params|
        write(params[:working_dir], 'app.rb', "puts 2\n")
        true
      end.returns({ success: true, response: { content: 'Done' } })

      answer, diff = Agent::Runner.call({ mode: :baseline, full_eval_path: @source, task_content: 'Task' })

      assert_equal 'Done', answer
      assert_includes diff, '+puts 2'
    end

    def test_the_diff_shows_committed_added_changed_and_deleted_files
      in_sandbox do |sandbox|
        write(sandbox.path, 'committed.rb', "committed\n")
        git(sandbox.path, 'add', '.')
        git(sandbox.path, 'commit', '--quiet', '-m', 'work')
        write(sandbox.path, 'added.rb', "added\n")
        write(sandbox.path, 'app.rb', "puts 2\n")
        FileUtils.rm(File.join(sandbox.path, 'old.rb'))

        diff = sandbox.capture_diff

        ['+committed', '+added', '-puts 1', '+puts 2', '-puts 0'].each { |line| assert_includes diff, line }
      end
    end

    def test_the_diff_accepts_text_that_is_not_utf8
      in_sandbox do |sandbox|
        File.binwrite(File.join(sandbox.path, 'app.rb'), "caf\xE9\n")

        assert_includes sandbox.capture_diff, "+caf\uFFFD"
      end
    end

    def test_removing_the_git_directory_does_not_hide_changes
      in_sandbox do |sandbox|
        FileUtils.rm_rf(File.join(sandbox.path, '.git'))
        write(sandbox.path, 'app.rb', "puts 2\n")

        assert_includes sandbox.capture_diff, '+puts 2'
      end
    end

    def test_the_container_is_stopped_before_the_diff
      in_sandbox do |sandbox|
        sandbox.instance_variable_set(:@container_id, 'abc')
        sandbox.stubs(:system).with { |*args| args.include?('stop') }.returns(false)
        Open3.stubs(:capture2e).returns(['Cannot connect to the Docker daemon', stub(success?: false)])

        error = assert_raises(RuntimeError) { sandbox.capture_diff }

        assert_includes error.message, 'abc'
        sandbox.instance_variable_set(:@container_id, nil)
      end
    end

    private

    def silence_warnings
      verbose = $VERBOSE
      $VERBOSE = nil
      yield
    ensure
      $VERBOSE = verbose
    end

    def in_sandbox(&)
      Execution::Sandbox.run(@source, &)
    end

    def assert_no_program_runs(captures: 1)
      in_sandbox do |sandbox|
        yield sandbox if block_given?
        diffs = Array.new(captures) do |number|
          write(sandbox.path, 'app.rb', "puts #{number + 2}\n")
          sandbox.capture_diff
        end

        refute_path_exists @marker, 'a program ran on the host'
        diffs.each_with_index { |diff, number| assert_includes diff, "+puts #{number + 2}" }
      end
    end

    def filter_config
      "[filter \"x\"]\n\tclean = #{@script}\n"
    end

    def snapshot(repository)
      %w[config index HEAD].map { |file| File.binread(File.join(repository, '.git', file)) } <<
        IO.popen(%w[git log --format=%H%s], chdir: repository, &:read)
    end

    def git(dir, *)
      assert system({ 'GIT_DIR' => nil, 'GIT_INDEX_FILE' => nil, 'GIT_WORK_TREE' => nil }, 'git', *, chdir: dir)
    end

    def with_env(values)
      saved = values.to_h { |name, _| [name, ENV.fetch(name, nil)] }
      ENV.update(values)
      yield
    ensure
      ENV.update(saved)
    end

    def write(dir, relative, content)
      path = File.join(dir, relative)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
      path
    end

    def append(dir, relative, content)
      File.write(File.join(dir, relative), content, mode: 'a')
    end
  end
end
