# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Tools
    # Tests for SkillBench::Tools::RunCommand
    class RunCommandTest < Minitest::Test
      def setup
        # Reset config to allow echo command
        SkillBench::Config.reset
        SkillBench::Config.allowed_commands = %w[echo]
      end

      def test_call_executes_command
        # Host execution is refused by default; opt in explicitly for this test.
        SkillBench::Config.allow_host_execution = true

        Dir.mktmpdir do |dir|
          working_dir = Pathname.new(dir).expand_path

          result = RunCommand.call('echo test', working_dir)

          assert_match(/STDOUT:\ntest/, result)
          assert_match(/Exit Status: 0/, result)
        end
      end

      def test_call_refuses_host_execution_when_not_isolated_and_not_allowed
        Dir.mktmpdir do |dir|
          working_dir = Pathname.new(dir).expand_path

          # Nothing must be spawned when the fail-closed refusal triggers.
          Open3.expects(:popen3).never

          result = RunCommand.call('echo test', working_dir)

          assert_match(/Command execution refused/, result)
          assert_match(/allow_host_execution/, result)
          # The refusal must not leak the configured allowlist.
          refute_match(/echo/, result)
        end
      end

      def test_call_executes_on_host_with_warning_when_explicitly_allowed
        SkillBench::Config.allow_host_execution = true

        Dir.mktmpdir do |dir|
          working_dir = Pathname.new(dir).expand_path

          result = nil
          _out, err = capture_io do
            result = RunCommand.call('echo test', working_dir)
          end

          assert_match(/STDOUT:\ntest/, result)
          assert_match(/Exit Status: 0/, result)
          assert_match(/no sandbox isolation/i, err)
          assert_match(/host/i, err)
        end
      end

      def test_call_executes_in_container
        Dir.mktmpdir do |dir|
          working_dir = Pathname.new(dir).expand_path
          container_id = 'mock-container-id'
          SkillBench::Config.max_execution_time = 7

          # Stub the spawn/watchdog seam to verify the docker invocation is built
          # correctly without requiring a real Docker daemon.
          status = mock('Process::Status')
          status.stubs(:exitstatus).returns(0)
          RunCommand.expects(:capture)
                    .with(['docker', 'exec', '-w', '/sandbox', container_id, 'timeout', '-k', '2', '7', 'echo', 'test'], { pgroup: true }, 7)
                    .returns(['test', '', status])

          result = nil
          _out, err = capture_io do
            result = RunCommand.call('echo test', working_dir, container_id)
          end

          assert_match(/STDOUT:\ntest/, result)
          assert_match(/Exit Status: 0/, result)
          # Container execution is isolated: no host-execution warning is emitted.
          assert_empty err
        end
      end

      def test_call_runs_with_args_when_no_argument_constraints_configured
        # Default (no command_argument_constraints) leaves behavior unchanged.
        SkillBench::Config.allow_host_execution = true

        Dir.mktmpdir do |dir|
          working_dir = Pathname.new(dir).expand_path

          result = RunCommand.call('echo hello world', working_dir)

          assert_match(/STDOUT:\nhello world/, result)
          assert_match(/Exit Status: 0/, result)
        end
      end

      # The refusal tests below allow host execution, so that only the check under
      # test can stop the command.
      def test_call_refuses_a_blocked_command_even_when_allowlisted
        SkillBench::Config.allow_host_execution = true
        SkillBench::Config.allowed_commands = %w[ruby]
        Open3.expects(:popen3).never

        result = Dir.mktmpdir { |dir| RunCommand.call('ruby -v', Pathname.new(dir)) }

        assert_equal "Error: Command 'ruby' is blocked for security reasons.", result
      end

      def test_call_refuses_a_command_that_is_not_in_the_allowlist
        SkillBench::Config.allow_host_execution = true
        Open3.expects(:popen3).never

        result = Dir.mktmpdir { |dir| RunCommand.call('ls', Pathname.new(dir)) }

        assert_equal "Error: Command 'ls' is not permitted.", result
      end

      def test_call_refuses_every_command_without_an_allowlist
        SkillBench::Config.allow_host_execution = true
        SkillBench::Config.allowed_commands = nil
        Open3.expects(:popen3).never

        result = Dir.mktmpdir { |dir| RunCommand.call('echo test', Pathname.new(dir)) }

        assert_equal(
          'Error: No allowed commands configured. Set allowed_commands in skill-bench.json or use --mode mock.',
          result
        )
      end

      def test_call_refuses_command_whose_args_hit_configured_constraint
        SkillBench::Config.allow_host_execution = true
        SkillBench::Config.command_argument_constraints = { 'echo' => ['-n'] }

        Dir.mktmpdir do |dir|
          working_dir = Pathname.new(dir).expand_path

          # The constraint must block before anything is executed.
          Open3.expects(:capture3).never

          result = RunCommand.call('echo -n test', working_dir)

          assert_equal(
            "Error: Command 'echo' arguments are not permitted by the configured argument constraints.",
            result
          )
        end
      end

      def test_call_runs_when_constrained_command_has_clean_args
        SkillBench::Config.allow_host_execution = true
        SkillBench::Config.command_argument_constraints = { 'echo' => ['-n'] }

        Dir.mktmpdir do |dir|
          working_dir = Pathname.new(dir).expand_path

          result = RunCommand.call('echo hello', working_dir)

          assert_match(/STDOUT:\nhello/, result)
          assert_match(/Exit Status: 0/, result)
        end
      end

      def test_call_returns_timeout_result_without_waiting_for_full_runtime
        SkillBench::Config.allow_host_execution = true
        SkillBench::Config.allowed_commands = %w[sleep]
        SkillBench::Config.max_execution_time = 1

        Dir.mktmpdir do |dir|
          working_dir = Pathname.new(dir).expand_path

          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          result = RunCommand.call('sleep 30', working_dir)
          elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

          # Same timeout shape as before — keyed on by callers/tests.
          assert_equal 'Error: Command execution timed out after 1 seconds.', result.strip
          # The watchdog must return shortly after the deadline rather than
          # blocking on the child for the full 30s sleep (the old bug).
          assert_operator elapsed, :<, 10, 'timeout must not block for the full child runtime'
        end
      end

      def test_call_kills_runaway_child_process_on_timeout
        SkillBench::Config.allow_host_execution = true
        SkillBench::Config.allowed_commands = %w[sleep]
        SkillBench::Config.max_execution_time = 1

        Dir.mktmpdir do |dir|
          working_dir = Pathname.new(dir).expand_path

          result = RunCommand.call('sleep 30', working_dir)

          assert_match(/timed out after 1 seconds/, result)
          # Proof the child is actually terminated and reaped: no lingering
          # `sleep` child remains under this process after the call returns.
          lingering = `pgrep -P #{Process.pid} sleep`.split

          assert_empty lingering, 'the runaway sleep child must be killed and reaped on timeout'
        end
      end

      def test_background_process_holding_stdout_cannot_outlast_the_limit
        Dir.mktmpdir do |dir|
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          result = run_script(dir, "sleep 30 &\necho $! > pid\n", limit: 1)
          elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          pid = Integer(File.read(File.join(dir, 'pid')))

          assert_equal 'Error: Command execution timed out after 1 seconds.', result
          assert_operator elapsed, :<, 4
          assert eventually { !process_alive?(pid) }, 'the background process must be gone'
        end
      end

      def test_timeout_leaves_no_process_of_the_group_even_when_term_is_ignored
        # The second script exits on TERM itself; only its child ignores the signal.
        ["trap '' TERM\nsleep 30 &\nwait\n", "(trap '' TERM; sleep 30) &\nwait\n"].each do |body|
          Dir.mktmpdir do |dir|
            result = run_script(dir, "echo $$ > pgid\n#{body}", limit: 1)
            pgid = Integer(File.read(File.join(dir, 'pgid')))

            assert_equal 'Error: Command execution timed out after 1 seconds.', result
            assert eventually { `pgrep -g #{pgid}`.empty? }, 'no process of the group may be left'
          end
        end
      end

      def test_background_process_that_does_not_hold_the_output_is_not_a_timeout
        Dir.mktmpdir do |dir|
          result = run_script(dir, "sleep 5 >/dev/null 2>&1 &\necho $! > pid\necho done\n", limit: 3)

          assert_equal "Exit Status: 0\nSTDOUT:\ndone\n\nSTDERR:\n\n", result
        ensure
          Process.kill('KILL', Integer(File.read(File.join(dir, 'pid'))))
        end
      end

      def test_a_command_that_leaves_its_process_group_is_stopped_at_the_limit
        Dir.mktmpdir do |dir|
          leave = 'Process.setpgid(0, Process.getpgid(Process.ppid)); sleep 10'
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          result = run_script(dir, "echo $$ > pid\nexec '#{RbConfig.ruby}' --disable-gems -e '#{leave}'\n", limit: 1)
          elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

          assert_equal 'Error: Command execution timed out after 1 seconds.', result
          assert_operator elapsed, :<, 4
          refute process_alive?(Integer(File.read(File.join(dir, 'pid')))), 'the command must be gone'
        end
      end

      def test_stdout_and_stderr_each_keep_their_first_50000_bytes
        Dir.mktmpdir do |dir|
          File.write(File.join(dir, 'out'), 'x' * 60_000)
          File.write(File.join(dir, 'err'), 'y' * 70_000)

          result = run_script(dir, "cat out\ncat err >&2\nexit 3\n")

          assert_equal <<~RESULT, result
            Exit Status: 3
            STDOUT:
            #{'x' * 50_000}
            [truncated: first 50000 of 60000 bytes shown]
            STDERR:
            #{'y' * 50_000}
            [truncated: first 50000 of 70000 bytes shown]
          RESULT
        end
      end

      def test_output_up_to_the_limit_is_unchanged
        ["h\u00e9llo \u2713\n", 'x' * 50_000].each do |text|
          Dir.mktmpdir do |dir|
            File.write(File.join(dir, 'out'), text)

            result = run_script(dir, "cat out\n")

            assert_equal "Exit Status: 0\nSTDOUT:\n#{text}\nSTDERR:\n\n", result
            assert_equal Encoding.default_external, result.encoding
          end
        end
      end

      def test_a_cut_inside_a_character_leaves_valid_utf8
        Dir.mktmpdir do |dir|
          File.write(File.join(dir, 'out'), "#{'x' * 49_999}\u00e9\u00e9")

          result = run_script(dir, "cat out\n")

          assert_predicate result, :valid_encoding?
          assert_includes result, "STDOUT:\n#{'x' * 49_999}\n[truncated: first 50000 of 50003 bytes shown]\n"
        end
      end

      def test_host_commands_do_not_inherit_git_variables
        SkillBench::Config.stubs(:allowed_commands).returns(%w[env])
        SkillBench::Config.stubs(:allow_host_execution).returns(true)
        saved = ENV.fetch('GIT_DIR', nil)
        ENV['GIT_DIR'] = '/another/repository'

        result = Dir.mktmpdir { |dir| RunCommand.call('env', Pathname.new(dir)) }

        assert_includes result, 'Exit Status: 0'
        refute_includes result, 'GIT_DIR'
      ensure
        ENV['GIT_DIR'] = saved
      end

      def test_call_enforces_argument_constraints_loaded_from_json_config
        config = {
          provider: 'mock',
          allowed_commands: %w[echo],
          allow_host_execution: true,
          command_argument_constraints: { 'echo' => ['-n'] }
        }

        Dir.mktmpdir do |dir|
          Dir.chdir(dir) do
            File.write('skill-bench.json', JSON.generate(config))
            SkillBench::Config.reset

            working_dir = Pathname.new(dir).expand_path

            # The constraint loaded from skill-bench.json (symbol-keyed after
            # symbolize_names) must block execution before anything is spawned.
            Open3.expects(:popen3).never
            result = RunCommand.call('echo -n test', working_dir)

            assert_equal(
              "Error: Command 'echo' arguments are not permitted by the configured argument constraints.",
              result
            )
          end
        end
      end

      private

      # Runs a shell script as an allowed command on the host, in +dir+.
      def run_script(dir, body, limit: 30)
        script = File.join(dir, 'script')
        File.write(script, "#!/bin/sh\n#{body}")
        File.chmod(0o755, script)
        SkillBench::Config.allow_host_execution = true
        SkillBench::Config.allowed_commands = [script]
        SkillBench::Config.max_execution_time = limit
        RunCommand.call(script, Pathname.new(dir))
      end

      # An orphan stays visible until init reaps it, so allow it one second.
      def eventually
        20.times { yield ? (return true) : sleep(0.05) }
        yield
      end

      def process_alive?(pid)
        Process.kill(0, pid)
        true
      rescue Errno::ESRCH
        false
      end
    end
  end
end
