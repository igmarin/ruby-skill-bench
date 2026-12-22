# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class GitDirFilesTest < Minitest::Test
    def setup
      @source = Dir.mktmpdir('git_dir_files_test')
      File.write(File.join(@source, 'app.rb'), 'puts 1')
      Execution::Sandbox.any_instance.stubs(:docker_available?).returns(false)
    end

    def teardown
      FileUtils.rm_rf(@source)
    end

    def test_reports_agent_files_and_not_gits_own
      in_sandbox do |sandbox, git_dir|
        assert_equal({ files: [], omitted: 0 }, sandbox.agent_git_files)

        write(git_dir, 'agent/ticket/pr-body.md', 'AC1 done')
        write(git_dir, 'hooks/pre-commit', 'run lint')
        write(sandbox.path, 'app.rb', 'puts 2')
        git(sandbox, 'checkout', '--quiet', '-b', 'work')
        git(sandbox, 'commit', '--quiet', '-am', 'change')
        git(sandbox, 'tag', '-a', 'v1', '-m', 'tag')
        git(sandbox, 'pack-refs', '--all')
        git(sandbox, 'reset', '--quiet', '--hard', 'HEAD~1')
        Execution::Sandbox.capture_diff(sandbox.path)

        assert_equal [
          { path: 'agent/ticket/pr-body.md', content: 'AC1 done' },
          { path: 'hooks/pre-commit', content: 'run lint' }
        ], sandbox.agent_git_files[:files]
      end
    end

    def test_never_follows_symlinks_out_of_the_sandbox
      write(@source, '../host_secret.txt', 'HOST SECRET')
      in_sandbox do |sandbox, git_dir|
        File.symlink(File.join(@source, '../host_secret.txt'), File.join(git_dir, 'draft.md'))
        File.symlink(File.dirname(@source), File.join(git_dir, 'drafts'))

        assert_empty sandbox.agent_git_files[:files]

        FileUtils.rm_rf(git_dir)
        File.symlink(@source, git_dir)

        assert_empty sandbox.agent_git_files[:files]
      end
    ensure
      FileUtils.rm_f(File.join(@source, '../host_secret.txt'))
    end

    def test_limits_size_and_count_and_repairs_encoding
      in_sandbox do |sandbox, git_dir|
        write(git_dir, 'a.md', 'x' * 10_000)
        File.binwrite(File.join(git_dir, 'b.bin'), "ok \xFF")
        30.times { |i| write(git_dir, "drafts/#{i}.md", 'draft') }

        result = sandbox.agent_git_files

        assert_equal Execution::GitDirFiles::MAX_FILES, result[:files].size
        assert_equal 12, result[:omitted]
        assert_equal Execution::GitDirFiles::MAX_FILE_BYTES + 3, result[:files].first[:content].length
        assert_predicate result[:files][1][:content], :valid_encoding?
      end
    end

    def test_skips_a_file_that_vanishes_while_listing
      in_sandbox do |sandbox, git_dir|
        write(git_dir, 'draft.md', 'draft')
        Find.stubs(:find).returns([File.join(git_dir, 'index.lock.tmp'), File.join(git_dir, 'draft.md')])

        assert_equal [{ path: 'draft.md', content: 'draft' }], sandbox.agent_git_files[:files]
      end
    end

    def test_stops_the_container_before_reading_files_its_processes_could_swap
      in_sandbox do |sandbox, git_dir|
        write(git_dir, 'draft.md', 'draft')
        sandbox.instance_variable_set(:@container_id, 'abc')
        events = sequence('events')
        sandbox.expects(:system).with('docker', 'stop', 'abc', out: File::NULL, err: File::NULL).once.in_sequence(events).returns(true)
        Find.expects(:find).once.in_sequence(events).returns([])

        sandbox.agent_git_files
      end
    end

    def test_kills_a_container_that_does_not_stop
      in_sandbox do |sandbox, git_dir|
        write(git_dir, 'draft.md', 'draft')
        sandbox.instance_variable_set(:@container_id, 'abc')
        sandbox.stubs(:system).returns(false)
        Open3.expects(:capture2e).with('docker', 'rm', '--force', 'abc').once.returns(['abc', stub(success?: true)])

        assert_equal 1, sandbox.agent_git_files[:files].size
      end
    end

    # Containers run with --rm, so one that crashed is already removed.
    def test_reads_files_when_the_container_is_already_gone
      in_sandbox do |sandbox, git_dir|
        write(git_dir, 'draft.md', 'draft')
        sandbox.instance_variable_set(:@container_id, 'abc')
        sandbox.stubs(:system).returns(false)
        Open3.stubs(:capture2e).returns(['Error response from daemon: No such container: abc', stub(success?: false)])

        assert_equal 1, sandbox.agent_git_files[:files].size
      end
    end

    def test_does_not_read_files_while_the_container_may_still_run
      in_sandbox do |sandbox, _git_dir|
        sandbox.instance_variable_set(:@container_id, 'abc')
        sandbox.stubs(:system).returns(false)
        Open3.stubs(:capture2e).returns(['Cannot connect to the Docker daemon', stub(success?: false)])
        Find.expects(:find).never

        error = assert_raises(RuntimeError) { sandbox.agent_git_files }

        assert_includes error.message, 'abc'
      end
    end

    def test_reads_a_file_whose_name_is_not_valid_utf8
      in_sandbox do |sandbox, git_dir|
        begin
          write(git_dir, "caf\xE9.md", 'draft')
        rescue Errno::EILSEQ
          skip 'This file system only takes UTF-8 names'
        end

        assert_equal [{ path: "caf\uFFFD.md", content: 'draft' }], sandbox.agent_git_files[:files]
      end
    end

    private

    def in_sandbox
      Execution::Sandbox.run(@source) { |sandbox| yield sandbox, File.join(sandbox.path, '.git') }
    end

    def write(dir, relative, content)
      path = File.join(dir, relative)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
    end

    def git(sandbox, *)
      assert system(*Execution::Sandbox.git_command(*), chdir: sandbox.path)
    end
  end
end
