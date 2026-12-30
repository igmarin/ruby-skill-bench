# frozen_string_literal: true

require 'test_helper'
require 'skill_bench/tools/write_file'
require 'skill_bench/tools/read_file'

module SkillBench
  module Tools
    class SecurityTest < Minitest::Test
      def setup
        @working_dir = Pathname.new(Dir.mktmpdir).realpath
      end

      def teardown
        @working_dir.rmtree
      end

      def test_write_file_allows_separators
        result = WriteFile.call('subdir/file.txt', 'content', @working_dir)

        assert_match(/Successfully wrote/, result)
        assert_equal 'content', File.read(@working_dir.join('subdir/file.txt'))
      end

      def test_write_file_disallows_traversal
        assert_raises(ArgumentError) do
          WriteFile.call('../outside.txt', 'content', @working_dir)
        end
      end

      def test_write_file_allows_multiple_dots
        # Multiple dots are now allowed (e.g., .github/workflows/main.yml, hidden.test.txt)
        result = WriteFile.call('.hidden/file.test.txt', 'content', @working_dir)

        assert_match(/Successfully wrote/, result)
        assert_equal 'content', File.read(@working_dir.join('.hidden/file.test.txt'))
      end

      def test_write_file_allows_simple_filename
        result = WriteFile.call('safe.txt', 'content', @working_dir)

        assert_match(/Successfully wrote/, result)
        assert_equal 'content', File.read(@working_dir.join('safe.txt'))
      end

      def test_read_file_allows_subdirectories_and_multiple_dots
        # Create file first
        subdir = @working_dir.join('.github/workflows')
        subdir.mkpath
        target = subdir.join('main.ci.yml')
        File.write(target, 'test content')

        result = ReadFile.call('.github/workflows/main.ci.yml', @working_dir)

        assert_match(/test content/, result)
      end

      # The path is inside the working directory, so the containment check would
      # accept it: only the absolute-path check refuses it.
      def test_read_file_refuses_an_absolute_path
        target = @working_dir.join('file.txt')
        target.write('original')

        error = assert_raises(ArgumentError) { ReadFile.call(target.to_s, @working_dir) }

        assert_equal 'Absolute paths are not allowed', error.message
        assert_only_original_file(target)
      end

      def test_write_file_refuses_an_absolute_path
        path = @working_dir.join('file.txt').to_s

        error = assert_raises(ArgumentError) { WriteFile.call(path, 'content', @working_dir) }

        assert_equal 'Absolute paths are not allowed', error.message
        assert_empty @working_dir.children
      end

      def test_read_file_refuses_a_backslash
        target = @working_dir.join('dir\\file.txt')
        target.write('original')

        error = assert_raises(ArgumentError) { ReadFile.call('dir\\file.txt', @working_dir) }

        assert_equal 'Path traversal attempt: dir\\file.txt', error.message
        assert_only_original_file(target)
      end

      def test_write_file_refuses_a_backslash
        error = assert_raises(ArgumentError) { WriteFile.call('dir\\file.txt', 'content', @working_dir) }

        assert_equal 'Backslashes are not allowed in path: dir\\file.txt', error.message
        assert_empty @working_dir.children
      end

      # ReadFile returns this refusal instead of raising it.
      def test_read_file_refuses_an_invalid_character
        target = @working_dir.join('bad;name.txt')
        target.write('original')

        result = ReadFile.call('bad;name.txt', @working_dir)

        assert_equal(
          'Error: Invalid path. Allowed characters are letters, numbers, dot, underscore, hyphen, and slash.',
          result
        )
        assert_only_original_file(target)
      end

      def test_write_file_refuses_an_invalid_character
        error = assert_raises(ArgumentError) { WriteFile.call('bad;name.txt', 'content', @working_dir) }

        assert_equal 'Invalid characters in path: bad;name.txt', error.message
        assert_empty @working_dir.children
      end

      def test_secure_path_prevents_prefix_bypass
        # Base path: /tmp/sandbox
        # Requested path: ../sandbox-escaped/file.txt
        # Ensure it doesn't allow it just because it starts with "/tmp/sandbox"

        sandbox_name = @working_dir.basename.to_s
        escaped_dir = Pathname.new("#{@working_dir}-escaped")
        escaped_dir.mkpath
        begin
          error = assert_raises(ArgumentError) do
            Base.send(:secure_path, "../#{sandbox_name}-escaped/file.txt", @working_dir)
          end
          assert_match(/Path traversal attempt/, error.message)
        ensure
          escaped_dir.rmtree if escaped_dir.exist?
        end
      end

      def test_verify_symlink_safety_prevents_escape
        subdir = @working_dir.join('safe_dir')
        subdir.mkpath

        # Create an external directory
        external_dir = Pathname.new(Dir.mktmpdir).realpath

        begin
          # Create a symlink pointing outside the working directory
          symlink_path = subdir.join('symlink_to_external')
          File.symlink(external_dir.to_s, symlink_path.to_s)

          # Attempting to read or write through the symlink should fail
          assert_raises(ArgumentError) do
            Base.send(:secure_path, 'safe_dir/symlink_to_external/file.txt', @working_dir)
          end
        ensure
          external_dir.rmtree if external_dir.exist?
        end
      end

      def test_verify_symlink_safety_rejects_dangling_symlink
        subdir = @working_dir.join('safe_dir')
        subdir.mkpath

        # Create a dangling symlink
        dangling_symlink = subdir.join('broken_link')
        File.symlink('/does/not/exist/literally/anywhere', dangling_symlink.to_s)

        error = assert_raises(ArgumentError) do
          Base.send(:secure_path, 'safe_dir/broken_link/file.txt', @working_dir)
        end
        assert_match(/Dangling symlink/, error.message)
      end

      private

      # Asserts that +target+ is the only entry and still has its first content.
      def assert_only_original_file(target)
        assert_equal [target], @working_dir.children
        assert_equal 'original', target.read
      end
    end
  end
end
