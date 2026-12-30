# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Tools
    # Tests for SkillBench::Tools::RunCommand
    class RunCommandTest < Minitest::Test
      # The 2.2.2 blocklist without `ruby`. Written out, so that removing a name
      # from DANGEROUS_COMMANDS fails a test.
      ALWAYS_BLOCKED = %w[
        bash sh zsh fish dash ksh csh tcsh
        python python3 python2 perl node
        php lua tcl wish
        curl wget nc ncat socat
        eval exec
        sudo su doas
        chmod chown mount umount
        dd mkfs fdisk parted
        insmod rmmod modprobe
        systemctl service
        passwd useradd userdel groupadd groupdel
      ].freeze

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

      def test_call_runs_allowed_ruby_in_container
        SkillBench::Config.allowed_commands = %w[ruby]
        container_id = 'mock-container-id'
        status = mock('Process::Status')
        status.stubs(:exitstatus).returns(0)
        RunCommand.expects(:capture)
                  .with(['docker', 'exec', '-w', '/sandbox', container_id, 'timeout', '-k', '2', SkillBench::Config.max_execution_time.to_s,
                         'ruby', 'discount_test.rb'], { pgroup: true }, SkillBench::Config.max_execution_time)
                  .returns(['1 runs, 0 failures', '', status])

        result = RunCommand.call('ruby discount_test.rb', Pathname.new('/unused'), container_id)

        assert_match(/Exit Status: 0/, result)
        assert_match(/STDOUT:\n1 runs, 0 failures/, result)
      end

      def test_call_blocks_allowed_ruby_without_container
        SkillBench::Config.allowed_commands = %w[ruby]
        Open3.expects(:popen3).never

        [false, true].each do |host_execution|
          SkillBench::Config.allow_host_execution = host_execution

          result = RunCommand.call('ruby discount_test.rb', Pathname.new('/unused'))

          assert_equal "Error: Command 'ruby' is blocked for security reasons.", result, "allow_host_execution: #{host_execution}"
        end
      end

      def test_call_refuses_ruby_in_container_when_not_allowed
        Open3.expects(:popen3).never

        result = RunCommand.call('ruby discount_test.rb', Pathname.new('/unused'), 'mock-container-id')

        assert_equal "Error: Command 'ruby' is not permitted.", result
      end

      def test_call_blocks_the_rest_of_the_blocklist_with_and_without_container
        SkillBench::Config.allowed_commands = ALWAYS_BLOCKED
        SkillBench::Config.allow_host_execution = true
        Open3.expects(:popen3).never

        ALWAYS_BLOCKED.product([nil, 'mock-container-id']).each do |command, container_id|
          result = RunCommand.call("#{command} argument", Pathname.new('/unused'), container_id)

          assert_equal "Error: Command '#{command}' is blocked for security reasons.", result, "#{command}, container: #{container_id.inspect}"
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

      def test_long_stdout_and_stderr_are_returned_whole
        Dir.mktmpdir do |dir|
          File.write(File.join(dir, 'out'), 'x' * 60_000)
          File.write(File.join(dir, 'err'), 'y' * 70_000)

          result = run_script(dir, "cat out\ncat err >&2\nexit 3\n")

          assert_equal "Exit Status: 3\nSTDOUT:\n#{'x' * 60_000}\nSTDERR:\n#{'y' * 70_000}\n", result
          assert_equal Encoding.default_external, result.encoding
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
