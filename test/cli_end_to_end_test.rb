# frozen_string_literal: true

require 'test_helper'

module SkillBench
  # Runs whole commands through the CLI dispatcher with the mock provider.
  class CliEndToEndTest < Minitest::Test
    HANDLERS = {
      'init' => Cli::InitCommand,
      'run' => Cli::RunCommand,
      'compare' => Cli::CompareCommand,
      'skill' => Cli::SkillCommand,
      'eval' => Cli::EvalCommand,
      'validate' => Cli::ValidateCommand,
      'doctor' => Cli::ValidateCommand
    }.freeze

    def setup
      @original_dir = Dir.pwd
      @tmp_dir = Dir.mktmpdir('cli_end_to_end')
      Dir.chdir(@tmp_dir)
      Models::Config.instance_variable_set(:@loaded, nil)

      FileUtils.mkdir_p(%w[evals/a skills/one skills/two])
      File.write('evals/a/task.md', 'Task')
      File.write('skills/one/SKILL.md', 'One')
      File.write('skills/two/SKILL.md', 'Two')
      File.write('skill-bench.json', { provider: 'mock', config: {} }.to_json)
      write_criteria(minimum_delta: 0)
    end

    def teardown
      Dir.chdir(@original_dir)
      FileUtils.rm_rf(@tmp_dir)
      Models::Config.instance_variable_set(:@loaded, nil)
      Config.reset
    end

    def test_the_mock_provider_scores_both_runs_the_same
      code, out = cli('run', 'a', '--skill', 'one')

      assert_equal 0, code
      assert_match(%r{TOTAL +80/100 +80/100 +\+0}, out)
    end

    def test_the_second_run_prints_the_trend
      cli('run', 'a', '--skill', 'one')
      _code, out = cli('run', 'a', '--skill', 'one')

      assert_includes out, 'TREND: baseline →'
    end

    def test_the_second_repeated_run_prints_the_trend
      cli('run', 'a', '--skill', 'one', '--runs', '2')
      _code, out = cli('run', 'a', '--skill', 'one', '--runs', '2')

      assert_includes out, 'TREND: baseline →'
    end

    def test_compare_exits_0_when_both_variants_pass
      code, out = compare

      assert_equal 0, code
      assert_includes out, '| A: PASS | B: PASS |'
    end

    def test_compare_exits_1_when_the_variants_fail
      write_criteria(minimum_delta: 10) # the mock scores both runs the same

      code, out = compare

      assert_equal 1, code
      assert_includes out, '| A: FAIL | B: FAIL |'
    end

    def test_compare_reports_each_variant_under_its_own_label
      %w[one two].each do |name|
        failed = { success: false, response: { error: { message: "#{name} broke" } } }
        Services::RunnerService.stubs(:call).with(eval_name: 'a', skill_names: ["skills/#{name}"]).returns(failed)
      end

      _code, out = compare

      assert_includes out, 'skills/one: Error: one broke'
      assert_includes out, 'skills/two: Error: two broke'
    end

    def test_run_resolves_the_skill_through_the_pack_and_the_manifest
      FileUtils.mkdir_p('packed/three')
      File.write('packed/three/SKILL.md', 'Three')
      File.write('tile.json', { skills: { three: { path: 'packed/three/SKILL.md' } } }.to_json)
      # A pack is looked up next to the current directory, so this name points at the project itself.
      source = "owner/#{File.basename(@tmp_dir)}"
      File.write('reg.json', { packs: { mine: { source: source, tile: 'tile.json' } } }.to_json)

      code, out = cli('run', 'a', '--skill', 'three', '--pack', 'mine', '--registry-manifest', 'reg.json')

      assert_equal 0, code, out
    end

    def test_both_agents_get_the_step_limit_from_the_config_file
      File.write('skill-bench.json', { provider: 'openai', config: { api_key: 'fake-key', max_iterations: 7 } }.to_json)
      Execution::Sandbox.any_instance.stubs(:docker_available?).returns(false)
      stopped = { success: false, response: { error: { message: 'stop' } } }
      Agent::ReactAgent.expects(:call).twice.with { |params| params[:max_iterations] == 7 }.returns(stopped)

      assert_equal 1, cli('run', 'a', '--skill', 'one').first
    end

    def test_each_subcommand_reaches_its_handler
      HANDLERS.each do |name, handler|
        handler.expects(:call).with(['arg']).returns(7)

        assert_equal 7, CLI.call([name, 'arg']), name
      end
    end

    def test_an_unknown_subcommand_fails
      code = nil
      _out, err = capture_io { code = CLI.call(['rnu']) }

      assert_equal 1, code
      assert_includes err, 'Unknown subcommand: rnu'
    end

    private

    def cli(*argv)
      code = nil
      out, = capture_io { code = CLI.call(argv) }
      [code, out]
    end

    def compare
      cli('compare', 'one', '--variant-a', 'skills/one', '--variant-b', 'skills/two', '--eval', 'a')
    end

    def write_criteria(minimum_delta:)
      scores = { correctness: 30, skill_adherence: 25, code_quality: 20, test_coverage: 15, documentation: 10 }
      dimensions = scores.map { |name, max| { name: name, max_score: max } }
      File.write('evals/a/criteria.json', { pass_threshold: 70, minimum_delta: minimum_delta, dimensions: dimensions }.to_json)
    end
  end
end
