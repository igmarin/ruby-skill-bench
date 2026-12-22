# frozen_string_literal: true

require 'json'
require 'pathname'
require 'fileutils'
require 'tempfile'

module SkillBench
  class TrendTracker
    # Handles history file persistence operations including backup management
    class Persistence
      # @param history_file [String] Path to the history JSON file
      def initialize(history_file)
        @history_file = File.expand_path(history_file)
      end

      # Loads history from file with corruption recovery. A symlink counts as no
      # history, because its target would be copied into this directory.
      #
      # @return [Array<Hash>] List of historical entries
      def load
        return [] unless own_file?(history_file)

        parse(history_file)
      rescue JSON::ParserError => e
        backup = read_backup
        return backup if backup

        SkillBench::ErrorLogger.log_error(e, "History file #{history_file} corrupted")
        []
      end

      # Writes history to file atomically, snapshotting the previous good
      # version into the backup first.
      #
      # The existing history file (if any) is copied to +#{history_file}.bak+
      # before the new content is written, so the backup always holds the
      # previous good version rather than a duplicate of the current file. The
      # new content is serialized once and written via a temp-file + rename so
      # the main file is never left partially written. A symlink at either path is
      # replaced, never followed, because a cloned repository can contain one.
      # Returns a result hash so callers do not need to rescue SystemCallError.
      #
      # @param history [Array<Hash>] History entries to write
      # @return [Hash] { success: true } on success, { success: false, error: { message: '...' } } on failure
      def write(history)
        backup_previous_version
        replace(history_file, JSON.pretty_generate(history))

        { success: true }
      rescue SystemCallError => e
        { success: false, error: { message: e.message } }
      end

      private

      attr_reader :history_file

      # Copies the current history file to the backup path so the backup keeps
      # the previous good version. No-op on the first run when no history file
      # exists yet, or when it is damaged and the backup is good.
      # A failed copy is non-fatal: it warns and lets the main write proceed.
      #
      # @return [void]
      def backup_previous_version
        source = history_file
        return unless own_file?(source)
        return if damaged?(source) && read_backup

        replace("#{source}.bak", File.binread(source))
      rescue SystemCallError => e
        warn "Backup copy failed for #{source}: #{e.message}"
      end

      # Puts new content at a path by renaming a new temporary file over it.
      # The history and its backup keep the mode of an existing history file.
      #
      # @param path [String] The file to replace.
      # @param content [String] The new content.
      # @raise [SystemCallError] when the file cannot be written.
      # @return [void]
      def replace(path, content)
        mode = own_file?(history_file) ? File.stat(history_file).mode & 0o777 : 0o666 & ~File.umask
        temp = Tempfile.create(File.basename(path), File.dirname(path), binmode: true)
        temp.write(content)
        temp.chmod(mode)
        temp.close
        File.rename(temp.path, path)
      ensure
        temp&.close
        FileUtils.rm_f(temp.path) if temp
      end

      # @param path [String] The path to check.
      # @return [Boolean] true for a regular file that is not a symlink.
      def own_file?(path)
        File.file?(path) && !File.symlink?(path)
      end

      # @param path [String] The file to read.
      # @return [Array<Hash>] The entries in it.
      # @raise [JSON::ParserError] when it does not hold a list of entries.
      def parse(path)
        entries = JSON.parse(File.read(path), symbolize_names: true)
        return entries if entries.is_a?(Array) && entries.all?(Hash)

        raise JSON::ParserError, 'not a list of entries'
      end

      # @param path [String] The file to check.
      # @return [Boolean] true when it does not hold a list of entries.
      def damaged?(path)
        parse(path)
        false
      rescue JSON::ParserError
        true
      end

      # Reads backup file if it exists
      #
      # @return [Array<Hash>, nil] Backup data or nil if unavailable
      def read_backup
        backup_path = "#{history_file}.bak"
        return nil unless own_file?(backup_path)

        parse(backup_path)
      rescue JSON::ParserError
        nil
      end
    end
  end
end
