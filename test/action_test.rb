# frozen_string_literal: true

require 'test_helper'
require 'open3'
require 'yaml'

module SkillBench
  class ActionTest < Minitest::Test
    ACTION = YAML.safe_load_file(File.expand_path('../action.yml', __dir__))

    def test_installs_the_latest_gem_when_version_is_empty
      assert_equal '', ACTION.dig('inputs', 'version', 'default')
      assert_equal %w[install ruby-skill-bench], gem_arguments(version: '')
    end

    def test_installs_the_requested_gem_version
      assert_equal %w[install ruby-skill-bench --version 2.2.1], gem_arguments(version: '2.2.1')
    end

    def test_version_reaches_the_script_through_env
      assert_equal({ 'GEM_VERSION' => '${{ inputs.version }}' }, install_step['env'])
      refute_includes install_step['run'], '${{'
    end

    private

    def install_step
      ACTION.dig('runs', 'steps').find { |step| step['name'] == 'Install ruby-skill-bench' }
    end

    # Runs the install script with a stub `gem` that prints its arguments.
    def gem_arguments(version:)
      Dir.mktmpdir('action_test') do |dir|
        File.write(File.join(dir, 'gem'), "#!/bin/sh\nprintf '%s\\n' \"$@\"\n", perm: 0o755)
        env = { 'PATH' => "#{dir}:#{ENV.fetch('PATH')}", 'GEM_VERSION' => version }
        stdout, stderr, status = Open3.capture3(env, 'bash', '-eo', 'pipefail', '-c', install_step['run'])

        assert_predicate status, :success?, stderr
        stdout.split("\n")
      end
    end
  end
end
