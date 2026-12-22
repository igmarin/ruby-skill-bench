# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class ProjectFileTest < Minitest::Test
    def setup
      @original_dir = Dir.pwd
      @tmp_dir = Dir.mktmpdir('project_file_test')
      @outside = File.join(@tmp_dir, 'outside')
      @project = File.join(@tmp_dir, 'project')
      FileUtils.mkdir_p([@outside, @project])
      File.write(File.join(@outside, 'target'), 'original')
      Dir.chdir(@project)
    end

    def teardown
      Dir.chdir(@original_dir)
      FileUtils.rm_rf(@tmp_dir)
    end

    def test_writes_a_file_and_its_directories
      ProjectFile.write('a/b/file.txt', 'content')

      assert_equal 'content', File.read('a/b/file.txt')
    end

    def test_overwrites_a_regular_file
      File.write('file.txt', 'a longer old text')
      ProjectFile.write('file.txt', 'new')

      assert_equal 'new', File.read('file.txt')
    end

    def test_refuses_a_symlinked_file
      File.symlink(File.join(@outside, 'target'), 'file.txt')

      assert_refused('file.txt')
    end

    def test_refuses_a_dangling_symlink
      File.symlink(File.join(@outside, 'new-file'), 'file.txt')

      assert_refused('file.txt')
      refute_path_exists File.join(@outside, 'new-file')
    end

    def test_refuses_a_directory_that_leads_outside
      File.symlink(@outside, 'skills')

      assert_refused('skills/target')
      assert_refused('skills/new/SKILL.md')
      refute_path_exists File.join(@outside, 'new')
    end

    def test_refuses_a_dangling_directory
      File.symlink(File.join(@outside, 'new-dir'), 'skills')

      assert_refused('skills/new/SKILL.md')
      refute_path_exists File.join(@outside, 'new-dir')
    end

    def test_follows_a_directory_link_inside_the_project
      FileUtils.mkdir_p('shared/skills')
      File.symlink('shared/skills', 'skills')
      ProjectFile.write('skills/new/SKILL.md', 'content')

      assert_equal 'content', File.read('shared/skills/new/SKILL.md')
    end

    def test_accepts_a_path_outside_the_project_that_the_user_typed
      ProjectFile.write('../outside/typed.txt', 'content')

      assert_equal 'content', File.read(File.join(@outside, 'typed.txt'))
    end

    # Each command, also with --force, leaves everything outside the project alone.
    def test_commands_refuse_links_out_of_the_project
      commands = {
        'skill-bench.json' => -> { Commands::Init.run(provider: :mock, force: true) },
        'skills/x/SKILL.md' => -> { Commands::SkillNew.run(name: 'x', force: true) },
        'skills/x/skill.rb' => -> { Commands::SkillNew.run(name: 'x', mode: 'advanced', force: true) },
        'skills/x/service.rb' => -> { Commands::SkillNew.run(name: 'x', mode: 'rails', force: true) },
        'evals/x/task.md' => -> { Commands::EvalNew.run(name: 'x', force: true) },
        'evals/x/criteria.json' => -> { Commands::EvalNew.run(name: 'x', force: true) },
        'evals/x/rails_helper.rb' => -> { Commands::EvalNew.run(name: 'x', runtime: 'rails', force: true) }
      }
      commands.each do |path, command|
        %w[target dangling].each do |name|
          FileUtils.rm_rf(Dir.children('.'))
          FileUtils.mkdir_p(File.dirname(path))
          File.symlink(File.join(@outside, name), path)

          error = assert_raises(ArgumentError, "#{path} -> #{name}", &command)

          assert_match(/#{Regexp.escape(path)}.*symlink/, error.message)
          assert_outside_untouched
          assert_equal [path], Dir.glob('**/*').reject { |entry| File.directory?(entry) }, 'nothing else is written'
        end
      end
    end

    def test_eval_generate_refuses_a_linked_eval_before_the_paid_request
      FileUtils.mkdir_p(%w[skills/s evals])
      File.write('skills/s/SKILL.md', '# S')
      File.symlink(@outside, 'evals/x')
      Evaluation::Generator.any_instance.expects(:generate_eval).never

      result = Evaluation::Generator.new(skill_name: 's', eval_name: 'x', force: true).call

      refute result[:success]
      assert_match(/symlink/, result[:response][:error][:message])
      assert_outside_untouched
    end

    private

    def assert_refused(path)
      error = assert_raises(ArgumentError) { ProjectFile.write(path, 'planted') }

      assert_match(/symlink/, error.message)
      assert_equal 'original', File.read(File.join(@outside, 'target'))
    end

    def assert_outside_untouched
      assert_equal ['target'], Dir.children(@outside)
      assert_equal 'original', File.read(File.join(@outside, 'target'))
    end
  end
end
