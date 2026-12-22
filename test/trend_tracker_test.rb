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

    private

    def build_result(baseline_total: 30, context_total: 80, eval_name: 'test-eval', skill_names: ['test-skill'])
      {
        success: true,
        eval_name: eval_name,
        skill_names: skill_names,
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
