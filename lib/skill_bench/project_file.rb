# frozen_string_literal: true

require 'fileutils'

module SkillBench
  # Writes files into the project. A cloned repository can contain symlinks, so
  # a link must not lead a write to a file outside the project.
  module ProjectFile
    module_function

    # Writes a file and creates its directories.
    #
    # @param path [String] Path relative to the project, or absolute.
    # @param content [String] The content to write.
    # @return [void]
    # @raise [ArgumentError] when a symlink is in the way, as {check!} tells.
    def write(path, content)
      check!(path)
      FileUtils.mkdir_p(File.dirname(path))
      File.open(path, File::WRONLY | File::CREAT | File::TRUNC | File::NOFOLLOW) { |file| file.write(content) }
    end

    # Checks paths before anything is written. A directory link that stays in the
    # project is fine, and so is a path outside the project that the user typed.
    #
    # @param paths [Array<String>] The files to be written.
    # @return [void]
    # @raise [ArgumentError] when a path is a symlink, or a symlinked directory leads out of the project.
    def check!(*paths)
      paths.each do |path|
        raise ArgumentError, "#{path} is a symlink. Remove it first." if File.symlink?(path)
        raise ArgumentError, "#{path} is behind a symlink that leads out of the project." if leaves_project?(File.expand_path(path))
      end
    end

    # @param path [String] Absolute path of a file.
    # @return [Boolean] Whether a path that looks like it is in the project is really elsewhere.
    def leaves_project?(path)
      root = Dir.pwd
      return false unless inside?(path, root)

      parent = File.dirname(path)
      parent = File.dirname(parent) until File.exist?(parent) || File.symlink?(parent)
      # A dangling link has no real path.
      !File.exist?(parent) || !inside?(File.realpath(parent), File.realpath(root))
    end

    # @param path [String] Absolute path.
    # @param directory [String] Absolute path of a directory.
    # @return [Boolean] Whether the path is the directory or in it.
    def inside?(path, directory)
      path == directory || path.start_with?(File.join(directory, ''))
    end
    private_class_method :leaves_project?, :inside?
  end
end
