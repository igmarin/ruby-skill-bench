# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class CompareCommandTest < Minitest::Test
    def test_help_flag_prints_help
      exit_code = Cli::CompareCommand.call(['-h'])

      assert_equal 0, exit_code
    end

    def test_missing_skill_name
      exit_code = Cli::CompareCommand.call([])

      assert_equal 1, exit_code
    end

    def test_missing_variant_a
      stdout_orig = $stdout
      $stdout = StringIO.new
      begin
        exit_code = Cli::CompareCommand.call(['plan-tests', '--variant-b', 'pack:hanami', '--eval', 'evals/test'])
      ensure
        $stdout = stdout_orig
      end

      assert_equal 1, exit_code
    end

    def test_missing_variant_b
      stdout_orig = $stdout
      $stdout = StringIO.new
      begin
        exit_code = Cli::CompareCommand.call(['plan-tests', '--variant-a', 'pack:rails', '--eval', 'evals/test'])
      ensure
        $stdout = stdout_orig
      end

      assert_equal 1, exit_code
    end

    def test_missing_eval
      stdout_orig = $stdout
      $stdout = StringIO.new
      begin
        exit_code = Cli::CompareCommand.call(['plan-tests', '--variant-a', 'pack:rails', '--variant-b', 'pack:hanami'])
      ensure
        $stdout = stdout_orig
      end

      assert_equal 1, exit_code
    end

    def test_pack_variants_work_without_skill_sources
      in_project_with_packs do
        out, err = capture_io { compare('pack:one', 'pack:two') }

        assert_empty err
        assert_match(/^\| TOTAL/, out)
        refute_includes out, 'Error:'

        # Each pack keeps its own trend history, apart from `run --skill my-skill`.
        skills = JSON.parse(File.read('.skill-bench-trends.json')).map { |entry| entry['skill_names'] }

        assert_equal([%w[repo-one skills my-skill], %w[repo-two skills my-skill]], skills.map { |names| names.first.split('/').last(3) })
      end
    end

    def test_missing_pack_skill_stops_before_the_first_run
      in_project_with_packs do
        Services::RunnerService.any_instance.expects(:call).never
        _, err = capture_io { assert_equal 1, compare('pack:one', 'pack:missing') }

        assert_includes err, "Skill 'my-skill' not found in pack 'missing'"
      end
    end

    def test_path_variants_outside_the_project_are_still_refused
      in_project_with_packs do
        _, err = capture_io { assert_equal 1, compare('../repo-one/skills/my-skill', 'pack:two') }

        assert_includes err, 'Skill path escapes project boundary'
      end
    end

    private

    def compare(variant_a, variant_b)
      Cli::CompareCommand.call(['my-skill', '--variant-a', variant_a, '--variant-b', variant_b, '--eval', 'evals/my-eval'])
    end

    # Runs the block in a mock-provider project with two pack repositories next to it.
    def in_project_with_packs
      Dir.mktmpdir('compare_command_test') do |root|
        packs = %w[one two].to_h do |name|
          skill = File.join(root, "repo-#{name}", 'skills', 'my-skill')
          FileUtils.mkdir_p(skill)
          File.write(File.join(skill, 'SKILL.md'), "Skill #{name}")
          File.write(File.join(root, "repo-#{name}", 'tile.json'), JSON.generate(skills: { 'my-skill' => { path: 'skills/my-skill' } }))
          [name, { source: "repo-#{name}", tile: 'tile.json' }]
        end
        FileUtils.mkdir_p([File.join(root, 'agent-mcp-runtime'), File.join(root, 'project')])
        File.write(File.join(root, 'agent-mcp-runtime', 'registry.json'), JSON.generate(packs: packs))

        Dir.chdir(File.join(root, 'project')) do
          File.write('skill-bench.json', JSON.generate(provider: 'mock'))
          Commands::EvalNew.run(name: 'my-eval')
          yield
        end
      end
    end
  end
end
