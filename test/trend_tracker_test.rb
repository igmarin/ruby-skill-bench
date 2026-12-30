# frozen_string_literal: true

require 'test_helper'
require 'json'

module SkillBench
  class TrendTrackerTest < Minitest::Test
    def setup
      @tmp_dir = Dir.mktmpdir('trend_tracker_test')
      @history_file = File.join(@tmp_dir, 'history.json')
    end

    def teardown
      FileUtils.rm_rf(@tmp_dir)
    end

    def test_records_eval_result
      tracker = TrendTracker.new(history_file: @history_file)
      result = build_result

      record = tracker.record(result)

      assert record[:success]
      assert_path_exists @history_file
    end

    def test_loads_previous_runs
      tracker = TrendTracker.new(history_file: @history_file)
      tracker.record(build_result(baseline_total: 30, context_total: 80))
      tracker.record(build_result(baseline_total: 35, context_total: 85))

      history = tracker.history

      assert_equal 2, history.size
    end

    def test_computes_trend_against_previous
      tracker = TrendTracker.new(history_file: @history_file)
      tracker.record(build_result(baseline_total: 30, context_total: 80))

      trend = tracker.trend_for(build_result(baseline_total: 35, context_total: 90))

      assert_equal :improved, trend[:context_trend]
      assert_equal 10, trend[:context_delta]
      assert_equal 5, trend[:baseline_delta]
    end

    def test_trend_has_no_float_noise
      tracker = TrendTracker.new(history_file: @history_file)
      # Entries written before 2.2.1 hold unrounded totals.
      tracker.record(build_result(baseline_total: 32.800000000000004, context_total: 80.1))

      trend = tracker.trend_for(build_result(baseline_total: 32.8, context_total: 74.55))

      assert_equal :unchanged, trend[:baseline_trend]
      assert_equal '[0.0, -5.55, 5.55]', [trend[:baseline_delta], trend[:context_delta], trend.dig(:judge_variance, :spread)].to_s
    end

    def test_computes_trend_unchanged
      tracker = TrendTracker.new(history_file: @history_file)
      tracker.record(build_result(baseline_total: 30, context_total: 80))

      trend = tracker.trend_for(build_result(baseline_total: 30, context_total: 80))

      assert_equal :unchanged, trend[:context_trend]
    end

    def test_returns_no_trend_when_no_history
      tracker = TrendTracker.new(history_file: @history_file)

      trend = tracker.trend_for(build_result)

      assert_nil trend
    end

    def test_only_compares_runs_for_same_eval_and_skill
      tracker = TrendTracker.new(history_file: @history_file)
      tracker.record(build_result(eval_name: 'eval-a', skill_names: ['skill-a'], context_total: 80))
      tracker.record(build_result(eval_name: 'eval-b', skill_names: ['skill-b'], context_total: 50))

      trend = tracker.trend_for(build_result(eval_name: 'eval-a', skill_names: ['skill-a'], context_total: 90))

      assert_equal :improved, trend[:context_trend]
      assert_equal 10, trend[:context_delta]
    end

    def test_includes_judge_variance_from_matching_history_plus_current
      tracker = TrendTracker.new(history_file: @history_file)
      tracker.record(build_result(context_total: 80))

      trend = tracker.trend_for(build_result(context_total: 86))
      stats = trend[:judge_variance]

      assert_equal 2, stats[:n]
      assert_in_delta 83.0, stats[:mean]
      assert_in_delta 6.0, stats[:spread]
    end

    def test_returns_no_trend_when_no_matching_eval_or_skill
      tracker = TrendTracker.new(history_file: @history_file)
      tracker.record(build_result(eval_name: 'eval-a', skill_names: ['skill-a'], context_total: 80))

      trend = tracker.trend_for(build_result(eval_name: 'eval-b', skill_names: ['skill-b'], context_total: 90))

      assert_nil trend
    end

    def test_first_write_creates_no_backup
      tracker = TrendTracker.new(history_file: @history_file)

      result = tracker.record(build_result)

      assert result[:success]
      refute_path_exists "#{@history_file}.bak", 'first run has no previous version to back up'
    end

    def test_backup_holds_previous_version_not_current
      tracker = TrendTracker.new(history_file: @history_file)
      tracker.record(build_result(context_total: 80))
      tracker.record(build_result(context_total: 90))

      main = JSON.parse(File.read(@history_file), symbolize_names: true)
      backup = JSON.parse(File.read("#{@history_file}.bak"), symbolize_names: true)

      assert_equal 2, main.size
      assert_equal 1, backup.size
      assert_equal 80, backup.first[:context_total]
    end

    # A cloned repository can contain these links.
    def test_recording_never_writes_through_a_symlink
      target = File.join(@tmp_dir, 'target')
      ['', '.bak', '.tmp'].each do |suffix|
        File.write(target, 'original')
        FileUtils.rm_f(Dir.glob("#{@history_file}*"))
        File.write(@history_file, '[]') unless suffix.empty?
        File.symlink(target, "#{@history_file}#{suffix}")

        assert TrendTracker.new(history_file: @history_file).record(build_result)[:success]
        assert_equal 'original', File.read(target), "wrote through the link at '#{suffix}'"
        refute File.symlink?(@history_file)
        assert_equal 1, JSON.parse(File.read(@history_file)).size
      end
    end

    def test_linked_files_are_never_read_into_the_history
      target = File.join(@tmp_dir, 'target')
      File.write(target, '[{"token":"PRIVATE"}]')

      ['', '.bak'].each do |suffix|
        FileUtils.rm_f(Dir.glob("#{@history_file}*"))
        File.write(@history_file, '{broken') unless suffix.empty?
        File.symlink(target, "#{@history_file}#{suffix}")
        2.times { TrendTracker.new(history_file: @history_file).record(build_result) }

        Dir.glob("#{@history_file}*").each { |file| refute_includes File.read(file), 'PRIVATE' }
      end
    end

    def test_a_damaged_history_does_not_replace_a_good_backup
      ['{broken', 'null'].each do |damaged|
        File.write(@history_file, damaged)
        File.write("#{@history_file}.bak", '[{"old":1}]')

        TrendTracker.new(history_file: @history_file).record(build_result)

        assert_equal '[{"old":1}]', File.read("#{@history_file}.bak")
        assert_equal 2, JSON.parse(File.read(@history_file)).size
      end
    end

    def test_a_damaged_history_without_a_backup_is_kept_as_the_backup
      File.write(@history_file, '{broken')

      TrendTracker.new(history_file: @history_file).record(build_result)

      assert_equal '{broken', File.read("#{@history_file}.bak")
    end

    def test_backup_does_not_copy_the_target_of_a_linked_history
      target = File.join(@tmp_dir, 'target')
      File.write(target, 'private')
      File.symlink(target, @history_file)

      TrendTracker.new(history_file: @history_file).record(build_result)

      refute_path_exists "#{@history_file}.bak"
    end

    def test_recording_keeps_the_file_mode_and_leaves_no_temporary_file
      tracker = TrendTracker.new(history_file: @history_file)
      tracker.record(build_result)

      assert_equal 0o666 & ~File.umask, File.stat(@history_file).mode & 0o777

      FileUtils.chmod(0o600, @history_file)
      tracker.record(build_result)

      ["#{@history_file}.bak", @history_file].each { |file| assert_equal 0o600, File.stat(file).mode & 0o777 }
      assert_equal %w[history.json history.json.bak], Dir.children(@tmp_dir).sort
    end

    def test_a_failed_write_leaves_no_temporary_file
      FileUtils.mkdir_p(File.join(@history_file, 'not_empty'))

      refute TrendTracker::Persistence.new(@history_file).write([])[:success]
      assert_equal ['history.json'], Dir.children(@tmp_dir)
    end

    def test_a_directory_inside_the_project_is_stored_relative_to_it
      in_project do
        FileUtils.mkdir_p('..x/e1')

        [%w[evals/e1 skills/s1], %w[./evals/e1/ skills//s1/], [File.expand_path('evals/e1'), File.expand_path('skills/s1')]].each do |eval_path, skill_path|
          entry = record_run(eval_path: eval_path, skill_path: skill_path)

          assert_equal ['evals/e1', ['skills/s1']], entry.values_at(:eval_name, :skill_names)
        end
        assert_equal '..x/e1', identity(eval_path: '..x/e1')[:eval_name]
        assert_equal '.', identity(eval_path: '.')[:eval_name]
      end
    end

    def test_a_directory_outside_the_project_is_stored_as_an_absolute_path
      in_project do
        root = File.realpath(@tmp_dir)
        # The second name starts with the project's own name.
        FileUtils.mkdir_p(['../other/e1', '../project-2/s1'])

        entry = record_run(eval_path: '../other/e1', skill_path: "#{root}/project-2/s1")

        assert_equal ["#{root}/other/e1", ["#{root}/project-2/s1"]], entry.values_at(:eval_name, :skill_names)
      end
    end

    def test_a_new_entry_records_what_was_run
      in_project do
        entry = record_run(provider: 'openai', model: 'gpt-6-luna')

        assert_equal ['openai', 'gpt-6-luna', VERSION, TrendTracker::SCHEMA_VERSION],
                     entry.values_at(:provider, :model, :gem_version, :schema_version)
        assert_match(/\A\h{64}\z/, entry[:skill_fingerprint])
        assert_match(/\A\h{64}\z/, entry[:eval_fingerprint])
        assert_equal entry.slice(:skill_fingerprint, :eval_fingerprint), identity.slice(:skill_fingerprint, :eval_fingerprint)
      end
    end

    def test_the_skill_fingerprint_covers_every_file_of_the_skill
      in_project do
        seen = [identity]
        File.write('skills/s1/SKILL.md', 'Edited')
        seen << identity
        FileUtils.mkdir_p('skills/s1/references')
        File.write('skills/s1/references/a.md', 'one')
        seen << identity
        File.write('skills/s1/references/a.md', 'two')
        seen << identity
        File.rename('skills/s1/references/a.md', 'skills/s1/references/b.md')
        seen << identity

        assert_equal 5, seen.map { |run| run[:skill_fingerprint] }.uniq.size
        assert_equal 1, seen.map { |run| run[:eval_fingerprint] }.uniq.size
      end
    end

    def test_a_dangling_link_in_the_skill_does_not_stop_the_run
      in_project do
        before = identity[:skill_fingerprint]
        File.symlink('missing', 'skills/s1/link')

        assert_equal before, identity[:skill_fingerprint]
      end
    end

    # A pack may list a skill whose directory is not there. The run still scores the others.
    def test_a_skill_directory_that_does_not_exist_does_not_stop_the_run
      in_project do
        assert_match(/\A\h{64}\z/, identity(skill_path: 'skills/gone')[:skill_fingerprint])
      end
    end

    def test_a_skill_that_contains_the_project_is_fingerprinted_by_its_skill_file
      in_project do
        File.write('SKILL.md', 'Root skill')
        before = identity(skill_path: './')[:skill_fingerprint]
        File.write('evals/e1/task.md', 'Edited')

        assert_equal before, identity(skill_path: './')[:skill_fingerprint]

        File.write('SKILL.md', 'Edited')

        refute_equal before, identity(skill_path: './')[:skill_fingerprint]
      end
    end

    # The agent gets these files or is judged by them, so each one changes the question.
    def test_the_eval_fingerprint_covers_every_file_of_the_eval
      in_project do
        FileUtils.mkdir_p('evals/e1/source')
        seen = [identity]
        %w[task.md criteria.json follow_ups.json metadata.json source/app.rb].each do |file|
          File.write("evals/e1/#{file}", 'Edited')
          seen << identity
        end
        File.delete('evals/e1/criteria.json')
        seen << identity

        assert_equal 7, seen.map { |run| run[:eval_fingerprint] }.uniq.size
        assert_equal 1, seen.map { |run| run[:skill_fingerprint] }.uniq.size
      end
    end

    # The sandbox copies hidden files, so the agent gets them too.
    def test_the_eval_fingerprint_covers_the_hidden_files_the_agent_gets
      in_project do
        FileUtils.mkdir_p('evals/e1/source/.github')
        seen = [identity]
        %w[source/.rubocop.yml source/.github/ci.yml].each do |file|
          File.write("evals/e1/#{file}", 'Edited')
          seen << identity
        end

        assert_equal 3, seen.map { |run| run[:eval_fingerprint] }.uniq.size
      end
    end

    def test_git_data_and_finder_files_in_the_eval_do_not_start_a_new_trend
      in_project do
        FileUtils.mkdir_p('evals/e1/source/.git')
        before = identity[:eval_fingerprint]
        %w[.DS_Store source/.DS_Store source/.git/index].each { |file| File.write("evals/e1/#{file}", 'junk') }

        assert_equal before, identity[:eval_fingerprint]
      end
    end

    def test_an_eval_that_contains_the_project_is_fingerprinted_by_its_own_files
      in_project do
        File.write('task.md', 'Root task')
        before = identity(eval_path: '.')[:eval_fingerprint]
        File.write('report.html', 'A saved report')

        assert_equal before, identity(eval_path: '.')[:eval_fingerprint]

        File.write('follow_ups.json', '["More"]')

        refute_equal before, identity(eval_path: '.')[:eval_fingerprint]
      end
    end

    def test_only_compares_runs_of_the_same_provider_and_model
      in_project do
        record_run(context_total: 80)

        assert_nil trend_of(provider: 'openai', model: 'gpt-a')
        record_run(provider: 'openai', model: 'gpt-a', context_total: 50)

        assert_nil trend_of(provider: 'openai', model: 'gpt-b')
        assert_nil trend_of(provider: 'openrouter', model: 'gpt-a')
        assert_equal 10, trend_of(context_total: 90)[:context_delta]
        assert_equal 40, trend_of(provider: 'openai', model: 'gpt-a', context_total: 90)[:context_delta]
      end
    end

    def test_an_entry_of_2_2_2_is_kept_unchanged_and_not_compared
      fixture = File.expand_path('fixtures/trends/2.2.2.json', __dir__)
      FileUtils.cp(fixture, @history_file)

      in_project do
        trend = :not_run
        _out, err = capture_io do
          trend = trend_of
          record_run
        end
        entries = JSON.parse(File.read(@history_file))

        assert_nil trend
        assert_empty err
        assert_equal 2, entries.size
        assert_equal JSON.parse(File.read(fixture)).first, entries.first
      end
    end

    def test_an_old_entry_without_skill_names_is_ignored
      File.write(@history_file, '[{"eval_name":"test-eval"}]')

      assert_nil TrendTracker.new(history_file: @history_file).trend_for(build_result)
    end

    def test_editing_the_skill_keeps_the_trend_but_restarts_the_judge_variance
      in_project do
        [80, 60].each { |total| record_run(context_total: total) }
        File.write('skills/s1/SKILL.md', 'Edited')

        trend = trend_of(context_total: 90)

        assert_equal 30, trend[:context_delta]
        assert_equal({ n: 1, mean: nil, stddev: nil, spread: nil }, trend[:judge_variance])

        record_run(context_total: 90)
        variance = trend_of(context_total: 94)[:judge_variance]

        assert_equal 2, variance[:n]
        assert_in_delta 4.0, variance[:spread]
      end
    end

    %w[task.md criteria.json].each do |file|
      define_method("test_changing_#{file.tr('.', '_')}_starts_a_new_trend") do
        in_project do
          original = File.read("evals/e1/#{file}")
          record_run(context_total: 80)
          File.write("evals/e1/#{file}", "#{original} ")

          assert_nil trend_of(context_total: 90)

          File.write("evals/e1/#{file}", original)

          assert_equal 10, trend_of(context_total: 90)[:context_delta]
        end
      end
    end

    private

    # Runs the block in a project directory with one eval and one skill.
    def in_project(&)
      project = File.join(@tmp_dir, 'project')
      FileUtils.mkdir_p(["#{project}/evals/e1", "#{project}/skills/s1"])
      File.write("#{project}/evals/e1/task.md", 'Task')
      File.write("#{project}/evals/e1/criteria.json", '{}')
      File.write("#{project}/skills/s1/SKILL.md", 'Skill')
      Dir.chdir(project, &)
    end

    def identity(eval_path: 'evals/e1', skill_path: 'skills/s1', provider: 'mock', model: 'mock')
      TrendTracker::RunIdentity.call(
        evaluation: Models::Eval.new(name: 'e1', path: eval_path), skills: [Models::Skill.new(name: 's1', path: skill_path)],
        provider: provider, model: model
      )
    end

    # Records a run and returns its entry as written to the file.
    def record_run(context_total: 80, **)
      assert TrendTracker.new(history_file: @history_file).record(build_result(context_total: context_total, **identity(**)))[:success]
      JSON.parse(File.read(@history_file), symbolize_names: true).last
    end

    def trend_of(context_total: 80, **)
      TrendTracker.new(history_file: @history_file).trend_for(build_result(context_total: context_total, **identity(**)))
    end

    def build_result(baseline_total: 30, context_total: 80, **identity)
      {
        success: true,
        identity: {
          eval_name: 'test-eval', skill_names: ['test-skill'], provider: 'mock', model: 'mock', gem_version: VERSION,
          schema_version: TrendTracker::SCHEMA_VERSION, skill_fingerprint: 'skill-1', eval_fingerprint: 'eval-1', **identity
        },
        response: {
          report: Struct.new(:verdict, :baseline_total, :context_total, :deltas, keyword_init: true).new(
            verdict: true,
            baseline_total: baseline_total,
            context_total: context_total,
            deltas: { 'correctness' => 16 }
          )
        }
      }
    end
  end
end
