# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Tools
    # Tests for SkillBench::Tools::ReadFile
    class ReadFileTest < Minitest::Test
      def test_call_reads_file
        Dir.mktmpdir do |dir|
          File.write(File.join(dir, 'test.txt'), 'Hello world')
          working_dir = Pathname.new(dir).expand_path

          result = ReadFile.call('test.txt', working_dir)

          assert_equal 'Hello world', result
        end
      end

      def test_call_returns_error_for_missing_file
        Dir.mktmpdir do |dir|
          working_dir = Pathname.new(dir).expand_path

          result = ReadFile.call('missing.txt', working_dir)

          assert_equal 'Error: File not found', result
        end
      end

      def test_call_cuts_a_file_over_50000_bytes
        assert_equal "#{'x' * 50_000}\n[truncated: first 50000 of 60000 bytes shown]", read('x' * 60_000)
      end

      def test_call_returns_files_up_to_the_limit_unchanged
        ['', "h\u00e9llo \u2713\n", 'x' * 50_000].each do |text|
          result = read(text)

          assert_equal text, result
          assert_equal Encoding.default_external, result.encoding
        end
      end

      def test_a_cut_inside_a_character_leaves_valid_utf8
        result = read("#{'x' * 49_999}\u00e9\u00e9")

        assert_predicate result, :valid_encoding?
        assert_equal "#{'x' * 49_999}\n[truncated: first 50000 of 50003 bytes shown]", result
      end

      def test_a_cut_marks_invalid_bytes_instead_of_dropping_them
        result = read("caf\xE9 au lait\n".b + ('x' * 50_000))

        assert_predicate result, :valid_encoding?
        assert result.start_with?("caf\uFFFD au lait\n"), result[0, 20].inspect
      end

      private

      def read(content)
        Dir.mktmpdir do |dir|
          File.write(File.join(dir, 'test.txt'), content)
          ReadFile.call('test.txt', Pathname.new(dir).expand_path)
        end
      end
    end
  end
end
