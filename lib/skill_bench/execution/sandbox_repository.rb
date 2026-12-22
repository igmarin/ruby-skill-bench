# frozen_string_literal: true

require 'fileutils'
require 'open3'

module SkillBench
  module Execution
    # Runs git on the host for a sandbox: commits the copied source, and later
    # shows what changed.
    #
    # The agent controls the sandbox's own `.git`, and git runs the programs named
    # in a repository's config. So the diff uses a copy of the git directory made
    # before the agent started, outside the sandbox and its container.
    class SandboxRepository
      # Options for every git call, so routine operations on untrusted files do
      # not launch external programs:
      #   - core.attributesFile=/dev/null  no user-level .gitattributes drivers
      #   - core.excludesFile=/dev/null    no personal ignore file, which would hide changes
      #   - core.fsmonitor=false           no fsmonitor hook program
      #   - core.hooksPath=/dev/null       no git hooks (pre-commit, etc.)
      #   - core.symlinks=false            symlinks treated as plain files
      # They do not make an untrusted repository safe: its config can still name
      # programs to run. Never run host git on a git directory the agent can write.
      HARDENING = [
        '-c', 'core.attributesFile=/dev/null',
        '-c', 'core.excludesFile=/dev/null',
        '-c', 'core.fsmonitor=false',
        '-c', 'core.hooksPath=/dev/null',
        '-c', 'core.symlinks=false'
      ].freeze

      # Commands that turn the copied source into a repository with one commit.
      SETUP = [
        ['init', '--quiet'],
        ['config', 'user.email', 'evaluator@example.com'],
        ['config', 'user.name', 'Evaluator Sandbox'],
        ['add', '.'],
        ['commit', '--quiet', '-m', 'Initial commit']
      ].freeze

      # Builds a hardened `git` argv: the binary, the hardening flags, then the
      # given subcommand and arguments.
      #
      # @param args [Array<String>] git subcommand and its arguments.
      # @return [Array<String>] full argv beginning with `git` and the flags.
      def self.command(*args)
        ['git', *HARDENING, *args]
      end

      # Environment for every git call. It drops inherited `GIT_*` variables, which
      # can point git at another repository (git sets some of them for hooks), and
      # ignores the user's and the system's git configuration.
      #
      # @return [Hash{String => String, nil}] variables to set, or to unset when nil.
      def self.env
        ENV.keys.grep(/\AGIT_/).to_h { |name| [name, nil] }.merge(
          'GIT_CONFIG_GLOBAL' => File::NULL,
          'GIT_CONFIG_NOSYSTEM' => '1',
          'GIT_ATTR_NOSYSTEM' => '1'
        )
      end

      # @param work_tree [String] The sandbox directory, with the source copied in.
      # @param baseline_dir [String] An empty directory outside the sandbox.
      def initialize(work_tree, baseline_dir)
        @work_tree = work_tree
        @baseline_git_dir = File.join(baseline_dir, '.git')
      end

      # Commits the source and keeps a copy of the git directory for {#diff}.
      #
      # @raise [RuntimeError] when a git command fails or the source brought a git directory.
      # @return [void]
      def setup
        git_dir = File.join(@work_tree, '.git')
        raise "Source left a git directory in #{@work_tree}" if File.exist?(git_dir) || File.symlink?(git_dir)

        SETUP.each { |args| run(*args) }
        FileUtils.cp_r(git_dir, @baseline_git_dir)
      end

      # Compares the files now in the sandbox with those at {#setup}. Work the agent
      # committed is included, gitignored files are not.
      #
      # @raise [RuntimeError] when a git command fails.
      # @return [String] The diff as valid UTF-8, empty when nothing changed.
      def diff
        baseline = ["--git-dir=#{@baseline_git_dir}", "--work-tree=#{@work_tree}"]
        run(*baseline, 'add', '.')

        argv = self.class.command(*baseline, 'diff', '--cached', '--no-ext-diff', '--no-textconv')
        output, status = Open3.capture2(self.class.env, *argv, chdir: @work_tree)
        raise "Failed to capture diff in #{@work_tree}" unless status.success?

        output.force_encoding(Encoding::UTF_8).scrub
      end

      private

      def run(*)
        argv = self.class.command(*)
        raise "Git command failed: #{argv.join(' ')}" unless system(self.class.env, *argv, chdir: @work_tree)
      end
    end
  end
end
