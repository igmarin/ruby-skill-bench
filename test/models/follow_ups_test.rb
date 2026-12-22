# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Models
    class FollowUpsTest < Minitest::Test
      def setup
        @dir = Dir.mktmpdir('follow_ups_test')
        File.write(File.join(@dir, 'task.md'), 'Task')
      end

      def teardown
        FileUtils.rm_rf(@dir)
      end

      def test_loads_messages_in_order
        write('["Why?", "Are you sure?"]')

        assert_equal ['Why?', 'Are you sure?'], FollowUps.load(@dir)
      end

      def test_is_empty_without_a_file
        assert_equal [], FollowUps.load(@dir)
      end

      def test_loading_an_eval_rejects_an_invalid_file
        ['{"a": 1}', '["ok", " "]', '[1]', '[broken'].each do |json|
          write(json)
          error = assert_raises(RuntimeError) { Eval.load(@dir) }

          assert_includes error.message, 'Failed to load follow_ups.json'
        end
      end

      private

      def write(json)
        File.write(File.join(@dir, 'follow_ups.json'), json)
      end
    end
  end
end
