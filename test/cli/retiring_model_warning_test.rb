# frozen_string_literal: true

require 'test_helper'
require 'open3'
require 'rbconfig'

module SkillBench
  module Cli
    # Runs the real executable. No API key is set, so no command reaches the network.
    class RetiringModelWarningTest < Minitest::Test
      ROOT = File.expand_path('../..', __dir__)
      WARNING = 'Warning: OpenAI shuts down'

      CRITERIA = {
        pass_threshold: 70, minimum_delta: 10,
        dimensions: { correctness: 30, skill_adherence: 25, code_quality: 20, test_coverage: 15, documentation: 10 }
                    .map { |name, max| { name: name, max_score: max } }
      }.to_json

      COMMANDS = [
        %w[run a --skill one],
        %w[run a --skill one --format json],
        %w[run a --skill one --format junit],
        %w[run --all --skill one --format json],
        %w[compare one --variant-a skills/one --variant-b skills/two --eval evals/a],
        %w[eval generate one --name new],
        %w[validate]
      ].freeze

      def test_every_command_warns_once_and_changes_nothing_else
        in_project do
          COMMANDS.each do |command|
            configure(model: 'gpt-6-luna')
            expected_out, expected_err, expected_status = skill_bench(command)
            configure(model: 'gpt-4o')
            out, err, status = skill_bench(command)

            assert_equal 1, err.scan(WARNING).size, "#{command.join(' ')}:\n#{err}"
            refute_includes expected_err, WARNING, command.join(' ')
            assert_equal expected_out, out, command.join(' ')
            assert_equal expected_status.exitstatus, status.exitstatus, command.join(' ')
          end
        end
      end

      def test_the_warning_names_the_model_the_date_and_the_replacement
        in_project do
          configure(model: 'gpt-4.1-mini', api_key: 'fake-key')
          _out, err, status = skill_bench(%w[validate])

          assert_includes err, 'gpt-4.1-mini on January 14, 2027'
          assert_includes err, 'gpt-6-luna'
          # Both variables win over the file, so changing only the file would not help.
          assert_includes err, 'config.model, SKILL_BENCH_OPENAI_MODEL or OPENAI_MODEL'
          assert_predicate status, :success?
        end
      end

      def test_warns_when_the_model_comes_from_the_environment_or_the_home_file
        in_project do
          configure(model: 'gpt-6-luna')

          assert_includes skill_bench(%w[validate], { 'SKILL_BENCH_OPENAI_MODEL' => 'gpt-4o' })[1], WARNING

          configure({})
          File.write(File.join(@home, 'skill-bench.json'), { providers: { openai: { model: 'gpt-4o' } } }.to_json)

          assert_includes skill_bench(%w[validate])[1], WARNING
        end
      end

      def test_validate_checks_the_file_given_with_config
        in_project do
          configure(model: 'gpt-6-luna')
          File.write('other.json', { provider: 'openai', config: { model: 'gpt-4o' } }.to_json)

          assert_includes skill_bench(%w[validate --config other.json])[1], WARNING
        end
      end

      def test_validate_can_still_read_a_config_from_a_pipe
        in_project do
          config = { provider: 'openai', config: { model: 'gpt-4o', api_key: 'fake-key' } }.to_json
          out, _err, status = skill_bench(%w[validate --config /dev/stdin], stdin: config)

          assert_includes out, '[PASS] config'
          assert_predicate status, :success?
        end
      end

      # On macOS a redirected /dev/stdin is a regular file that shares one read position.
      def test_validate_can_still_read_a_redirected_config
        in_project do
          configure(model: 'gpt-4o', api_key: 'fake-key')

          assert system({ 'HOME' => @home }, RbConfig.ruby, '-I', File.join(ROOT, 'lib'), File.join(ROOT, 'bin', 'skill-bench'),
                        'validate', '--config', '/dev/stdin', in: 'skill-bench.json', out: File::NULL, err: File::NULL)
        end
      end

      def test_matches_the_four_models_and_their_snapshots_only
        in_project do
          %w[gpt-4o gpt-4o-mini gpt-4.1 gpt-4.1-mini gpt-4o-2024-08-06 gpt-4.1-mini-2025-04-14].each do |model|
            assert_includes warning_for('openai', model), model
          end
          ['gpt-6-luna', 'gpt-4', 'gpt-4.1-nano', 'gpt-4o-audio-preview', 'gpt-4x1', 'my-gpt-4o', "gpt-4o\nx", 5, nil].each do |model|
            assert_empty warning_for('openai', model), model.inspect
          end
          %w[azure openrouter mock].each { |provider| assert_empty warning_for(provider, 'gpt-4o'), provider }
        end
      end

      def test_says_nothing_about_a_config_the_command_itself_refuses
        in_project do
          assert_empty warning_from_file(nil)
          ['{', '[]', '{}', '{"provider": 5}', '{"provider": "nope"}', '{"provider": "openai", "config": "x"}',
           "{\"provider\": \"\xFF\"}"].each do |content|
            assert_empty warning_from_file(content), content.inspect
          end
        end
      end

      def test_a_missing_config_does_not_stop_the_command
        in_project do
          out, err, status = skill_bench(%w[eval generate one --name new])

          assert_includes out, 'Generated eval: new'
          refute_includes err, WARNING
          assert_equal 0, status.exitstatus, err
        end
      end

      # The error comes from the generator, which runs after the warning.
      def test_an_unusable_config_reaches_the_command
        in_project do
          ['{', '{}', '{"provider": "nope"}'].each do |content|
            File.write('skill-bench.json', content)
            _out, err, status = skill_bench(%w[eval generate one --name new])

            refute_includes err, WARNING, content
            assert_includes err, 'Error: Configuration error:', content
            assert_equal 1, status.exitstatus, content
          end
        end
      end

      private

      def warning_for(provider, model)
        warning_from_file({ provider: provider, config: { model: model } }.to_json)
      end

      def warning_from_file(content)
        Models::Config.instance_variable_set(:@loaded, nil)
        # The Config store is global; keep other tests' models out of this.
        SkillBench::Config.stubs(:for_provider).returns({})
        content ? File.binwrite('skill-bench.json', content) : FileUtils.rm_f('skill-bench.json')
        capture_io { RetiringModelWarning.call }.join
      end

      def configure(config)
        File.write('skill-bench.json', { provider: 'openai', config: config }.to_json)
      end

      def skill_bench(command, env = {}, stdin: '')
        Open3.capture3({ 'HOME' => @home, **env }, RbConfig.ruby, '-I', File.join(ROOT, 'lib'),
                       File.join(ROOT, 'bin', 'skill-bench'), *command, stdin_data: stdin)
      end

      def in_project
        Dir.mktmpdir do |home|
          @home = home
          Dir.mktmpdir do |project|
            Dir.chdir(project) do
              FileUtils.mkdir_p(%w[evals/a evals/b skills/one skills/two])
              %w[a b].each do |name|
                File.write("evals/#{name}/task.md", 'Task')
                File.write("evals/#{name}/criteria.json", CRITERIA)
              end
              %w[one two].each { |name| File.write("skills/#{name}/SKILL.md", name) }
              yield
            end
          end
        end
      end
    end
  end
end
