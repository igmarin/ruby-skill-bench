# frozen_string_literal: true

require 'find'

module SkillBench
  module Execution
    # Reports the files an agent leaves in a sandbox's `.git` directory.
    #
    # The agent controls this tree and the harness reads it on the host, so only
    # regular files count and no symlink is followed.
    class GitDirFiles
      # Files git creates in its own directory after setup. Files that exist right
      # after setup, such as hooks from a git template, are recorded per sandbox.
      GIT_OWN_FILES = %r{
        \A(?:
          (?:objects|refs|logs|worktrees|modules|lfs|rebase-merge|rebase-apply|sequencer|rr-cache)/.* |
          info/(?:refs|sparse-checkout|grafts|commit-graphs?) |
          (?:index|config|config\.worktree|packed-refs|shallow|gc\.log|gc\.pid|[A-Z_]*HEAD)(?:\.lock)? |
          (?:COMMIT_EDIT|TAG_EDIT|MERGE_|SQUASH_|GITGUI_)MSG | MERGE_(?:MODE|RR|AUTOSTASH) | AUTO_MERGE |
          (?:BISECT|NOTES)_[A-Z_]+ | EDIT_DESCRIPTION
        )\z
      }x

      # Most files reported.
      MAX_FILES = 20

      # Most bytes read from each file.
      MAX_FILE_BYTES = 4_000

      # Records the files present before the agent starts.
      #
      # @param sandbox_dir [String] The sandbox directory, with its repository set up.
      def initialize(sandbox_dir)
        @git_dir = File.join(sandbox_dir, '.git')
        @initial = list
      end

      # Reads the files added since setup, without git's own.
      #
      # @return [Hash] :files, each with a :path relative to .git and its :content
      #   (shortened), and :omitted, the number of files left out.
      def call
        paths = (list - @initial).reject { |path| GIT_OWN_FILES.match?(path.scrub) }.sort
        files = paths.first(MAX_FILES).map { |path| { path: path.scrub, content: read(path) } }
        { files: files, omitted: paths.size - files.size }
      end

      private

      # Lists the regular files in the git directory.
      #
      # @return [Array<String>] Relative paths, not always valid UTF-8, or none when the directory is missing or a symlink.
      def list
        return [] if File.symlink?(@git_dir) || !File.directory?(@git_dir)

        Find.find(@git_dir).select { |file| regular?(file) }.map { |file| file.delete_prefix("#{@git_dir}/") }
      end

      # Whether a path is a regular file and not a symlink.
      #
      # @param file [String] The path.
      # @return [Boolean] false also for a file that vanished, as git's lock files do.
      def regular?(file)
        File.lstat(file).file?
      rescue SystemCallError
        false
      end

      # Reads the start of a file as valid UTF-8.
      #
      # @param path [String] Path relative to the git directory.
      # @return [String] The content, cut at {MAX_FILE_BYTES}, or a note when it cannot be read.
      def read(path)
        File.open(File.join(@git_dir, path), File::RDONLY | File::NOFOLLOW) do |file|
          text = file.read(MAX_FILE_BYTES).to_s.force_encoding(Encoding::UTF_8).scrub
          file.eof? ? text : "#{text}..."
        end
      rescue SystemCallError
        '(unreadable)'
      end
    end
  end
end
