# frozen_string_literal: true

require_relative '../test_helper'
require 'fileutils'
require 'tmpdir'

# Opt-in live Docker proof for container isolation (#89).
# Skips unless SKILL_BENCH_DOCKER_TESTS=1 and a Docker daemon is reachable.
class SandboxDockerLiveTest < Minitest::Test
  def setup
    skip 'Set SKILL_BENCH_DOCKER_TESTS=1 to run live Docker tests' unless ENV['SKILL_BENCH_DOCKER_TESTS'] == '1'
    skip 'Docker daemon not available' unless docker_daemon_available?

    @source_dir = Dir.mktmpdir('skill_bench_live_docker_')
    File.write(File.join(@source_dir, 'probe.txt'), "hello-live\n")
    SkillBench::Config.reset
    SkillBench::Config.allowed_commands = %w[echo cat true sleep]
    SkillBench::Config.allow_host_execution = false
  end

  def teardown
    FileUtils.rm_rf(@source_dir) if @source_dir
  end

  def test_run_command_executes_inside_live_container
    SkillBench::Execution::Sandbox.run(@source_dir) do |sandbox|
      refute_nil sandbox.container_id, 'expected a live container_id when Docker is available'

      working_dir = Pathname.new(sandbox.path)
      result = SkillBench::Tools::RunCommand.call('echo live-ok', working_dir, sandbox.container_id)

      assert_match(/Exit Status: 0/, result)
      assert_match(/STDOUT:\nlive-ok/, result)
    end
  end

  def test_container_is_stopped_after_sandbox_run
    container_id = nil

    SkillBench::Execution::Sandbox.run(@source_dir) do |sandbox|
      container_id = sandbox.container_id

      refute_nil container_id
    end

    refute_equal 'true', container_running(container_id), 'container should be stopped when the sandbox exits'
    # Docker removes a stopped --rm container in the background, after `docker stop` returns.
    100.times { container_running(container_id) ? sleep(0.1) : break }

    assert_nil container_running(container_id), 'container should be removed after the sandbox exits'
  end

  def test_timeout_stops_the_process_inside_the_container
    SkillBench::Config.max_execution_time = 1

    SkillBench::Execution::Sandbox.run(@source_dir) do |sandbox|
      result = SkillBench::Tools::RunCommand.call('sleep 30', Pathname.new(sandbox.path), sandbox.container_id)

      assert_equal 'Error: Command execution timed out after 1 seconds.', result
      50.times { container_processes(sandbox.container_id).include?('sleep 30') ? sleep(0.1) : break }

      processes = container_processes(sandbox.container_id)

      assert_includes processes, 'sleep infinity'
      refute_includes processes, 'sleep 30'
    end
  end

  private

  def container_processes(container_id)
    out, _err, _status = Open3.capture3('docker', 'top', container_id)
    out
  end

  # Returns 'true' or 'false', or nil when the container does not exist.
  def container_running(container_id)
    out, _err, status = Open3.capture3('docker', 'inspect', '--format', '{{.State.Running}}', container_id)
    out.strip if status.success?
  end

  def docker_daemon_available?
    _out, _err, status = Open3.capture3('docker', 'info')
    status.success?
  rescue Errno::ENOENT
    false
  end
end
