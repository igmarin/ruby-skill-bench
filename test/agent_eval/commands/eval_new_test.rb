# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Commands
    class EvalNewTest < Minitest::Test
      def setup
        @original_dir = Dir.pwd
        @tmp_dir = Dir.mktmpdir('eval_new_test')
        Dir.chdir(@tmp_dir)
        FileUtils.mkdir('evals')
      end

      def teardown
        Dir.chdir(@original_dir)
        FileUtils.rm_rf(@tmp_dir)
      end

      def test_run_creates_eval_with_default_runtime
        EvalNew.run(name: 'my-eval')

        assert_path_exists 'evals/my-eval/task.md'
        assert_path_exists 'evals/my-eval/criteria.json'
        refute_path_exists 'evals/my-eval/rails_helper.rb'

        criteria = JSON.parse(File.read('evals/my-eval/criteria.json'))

        assert_equal 'Evaluate ruby task', criteria['context']
      end

      def test_run_creates_rails_eval
        EvalNew.run(name: 'my-eval', runtime: 'rails')

        assert_path_exists 'evals/my-eval/task.md'
        assert_path_exists 'evals/my-eval/criteria.json'
        assert_path_exists 'evals/my-eval/rails_helper.rb'
      end

      def test_run_rejects_invalid_runtime
        error = assert_raises(ArgumentError) do
          EvalNew.run(name: 'my-eval', runtime: 'python')
        end

        assert_match(/Unsupported runtime 'python'/, error.message)
        assert_match(/Allowed: ruby, rails/, error.message)
        refute_path_exists 'evals/my-eval'
      end

      def test_run_refuses_a_name_with_a_dot_dot_segment
        FileUtils.mkdir_p(File.join(@tmp_dir, 'project', 'evals'))
        Dir.chdir(File.join(@tmp_dir, 'project'))

        ['../x', '../../x', 'a/../../x'].each do |name|
          error = assert_raises(ArgumentError) { EvalNew.run(name: name) }

          assert_match(/Invalid name/, error.message)
          assert_match(/\.\./, error.message)
        end

        refute_path_exists File.join(@tmp_dir, 'x')
        refute_path_exists File.join(@tmp_dir, 'project', 'x')
      end

      def test_run_refuses_an_absolute_path_name
        error = assert_raises(ArgumentError) { EvalNew.run(name: '/tmp/x') }

        assert_match(/Invalid name/, error.message)
        refute_path_exists 'evals/tmp'
      end

      def test_run_refuses_an_empty_name
        error = assert_raises(ArgumentError) { EvalNew.run(name: '') }

        assert_match(/Invalid name/, error.message)
        assert_match(/empty/, error.message)
        refute_path_exists 'evals/task.md'
      end

      def test_run_refuses_a_name_with_a_backslash
        error = assert_raises(ArgumentError) { EvalNew.run(name: '..\..\x') }

        assert_match(/Invalid name/, error.message)
        assert_match(/backslash/, error.message)
        refute_path_exists 'evals/..\..\x'
      end

      def test_run_refuses_a_name_with_a_dot_segment
        ['.', './', './.', './x', 'group/.'].each do |name|
          error = assert_raises(ArgumentError) { EvalNew.run(name: name) }

          assert_match(/Invalid name/, error.message, name)
          assert_match(/'\.' or '\.\.'/, error.message, name)
        end

        refute_path_exists 'evals/task.md'
        refute_path_exists 'evals/group'
        refute_path_exists 'evals/x'
      end

      def test_run_creates_a_nested_eval
        EvalNew.run(name: 'group/my-eval')

        assert_path_exists 'evals/group/my-eval/task.md'
        assert_path_exists 'evals/group/my-eval/criteria.json'
      end

      def test_run_accepts_a_name_with_two_dots_inside_it
        EvalNew.run(name: 'v1..2')

        assert_path_exists 'evals/v1..2/task.md'
      end

      def test_run_returns_the_files_it_creates
        assert_equal ['evals/my-eval/task.md', 'evals/my-eval/criteria.json'],
                     EvalNew.run(name: 'my-eval')

        assert_equal ['evals/my-rails-eval/task.md', 'evals/my-rails-eval/criteria.json',
                      'evals/my-rails-eval/rails_helper.rb'],
                     EvalNew.run(name: 'my-rails-eval', runtime: 'rails')
      end

      def test_run_refuses_to_overwrite_and_writes_nothing
        FileUtils.mkdir_p('evals/my-eval')
        File.write('evals/my-eval/criteria.json', 'mine')

        error = assert_raises(ArgumentError) { EvalNew.run(name: 'my-eval') }

        assert_equal 'evals/my-eval/criteria.json already exists. Use --force to overwrite.', error.message
        assert_equal 'mine', File.read('evals/my-eval/criteria.json')
        refute_path_exists 'evals/my-eval/task.md'
      end

      def test_run_overwrites_with_force
        EvalNew.run(name: 'my-eval')
        File.write('evals/my-eval/task.md', 'mine')

        EvalNew.run(name: 'my-eval', force: true)

        assert_includes File.read('evals/my-eval/task.md'), '# Eval: my-eval'
      end

      def test_task_template
        template = EvalNew.task_template('test-eval')

        assert_includes template, '# Eval: test-eval'
        assert_includes template, '## Task'
        assert_includes template, '## Success Criteria'
      end

      def test_default_criteria_generic
        criteria = EvalNew.default_criteria('generic')

        assert_equal 'Evaluate generic task', criteria[:context]
        assert_equal 5, criteria[:dimensions].size
        assert_equal(100, criteria[:dimensions].sum { |d| d[:max_score] })
        assert_equal 70, criteria[:pass_threshold]
        assert_equal 10, criteria[:minimum_delta]
      end

      def test_default_criteria_rails
        criteria = EvalNew.default_criteria('rails')

        assert_equal 'Evaluate rails task', criteria[:context]
      end

      def test_criteria_json_is_valid_json
        eval_path = File.join(@tmp_dir, 'evals', 'test-eval')
        FileUtils.mkpath(eval_path)

        EvalNew.create_criteria_json(eval_path, 'generic')
        content = File.read(File.join(eval_path, 'criteria.json'))
        parsed = JSON.parse(content)

        assert_equal 'Evaluate generic task', parsed['context']
        assert_equal 5, parsed['dimensions'].size
      end
    end
  end
end
