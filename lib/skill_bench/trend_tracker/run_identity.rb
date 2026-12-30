# frozen_string_literal: true

require 'digest'
require_relative '../version'

module SkillBench
  class TrendTracker
    # Describes what a run measured, so that only comparable runs are compared.
    #
    # Build it before the agents start: an edit made during a run belongs to the next one.
    class RunIdentity
      # The eval files SkillBench reads itself. They decide what is asked and how it is scored.
      EVAL_FILES = %w[task.md criteria.json follow_ups.json metadata.json].freeze

      # Entries of an eval that do not count: Git data, which the sandbox leaves out, and
      # the files macOS Finder writes on its own.
      IGNORED_EVAL_ENTRIES = %w[.git .ds_store].freeze

      # The file every skill has.
      SKILL_FILE = 'SKILL.md'

      # Builds the identity of a run.
      #
      # @param evaluation [SkillBench::Models::Eval] The resolved eval.
      # @param skills [Array<SkillBench::Models::Skill>] The resolved skills.
      # @param provider [String] Name of the provider.
      # @param model [String] Name of the model.
      # @return [Hash] :eval_name and :skill_names (directories), :provider, :model, :gem_version,
      #   :schema_version, :skill_fingerprint and :eval_fingerprint.
      def self.call(evaluation:, skills:, provider:, model:)
        new(evaluation: evaluation, skills: skills, provider: provider, model: model).call
      end

      # @param evaluation [SkillBench::Models::Eval] The resolved eval.
      # @param skills [Array<SkillBench::Models::Skill>] The resolved skills.
      # @param provider [String] Name of the provider.
      # @param model [String] Name of the model.
      def initialize(evaluation:, skills:, provider:, model:)
        @eval_path = evaluation.path
        @skill_paths = skills.map(&:path)
        @provider = provider
        @model = model
      end

      # Builds the identity of a run.
      #
      # @return [Hash] The identity, stored as it is in a history entry.
      def call
        {
          eval_name: stored_path(@eval_path),
          skill_names: @skill_paths.map { |path| stored_path(path) },
          provider: @provider,
          model: @model,
          gem_version: VERSION,
          schema_version: SCHEMA_VERSION,
          skill_fingerprint: skill_fingerprint,
          eval_fingerprint: eval_fingerprint
        }
      end

      private

      # Gives a directory one name, however it was typed. Works on bytes, because a
      # path need not be valid in the current locale.
      #
      # @param path [String] A directory, absolute or relative to the current one.
      # @return [String] The path relative to the current directory, or the absolute path when it is outside.
      def stored_path(path)
        absolute = File.absolute_path(path).b
        relative = "#{absolute}/".delete_prefix(project_prefix).delete_suffix('/')
        relative = '.'.b if relative.empty?
        relative.force_encoding(Encoding::UTF_8)
      end

      # @return [String] The current directory with a trailing slash, as bytes.
      def project_prefix
        File.join(Dir.pwd, '').b
      end

      # @return [String] One digest over the files of every skill, whatever their order.
      def skill_fingerprint
        digests = @skill_paths.map { |path| [stored_path(path), fingerprint(path, files_of(path, [SKILL_FILE]))] }
        digest_of(digests.uniq.sort)
      end

      # @return [String] One digest over the files of the eval. Hidden files count, because the
      #   sandbox copies them.
      def eval_fingerprint
        names = files_of(@eval_path, EVAL_FILES, File::FNM_DOTMATCH)
        fingerprint(@eval_path, names.reject { |name| ignored?(name) })
      end

      # @param name [String] A path relative to the eval directory.
      # @return [Boolean] true when it is, or is inside, one of {IGNORED_EVAL_ENTRIES}.
      def ignored?(name)
        name.b.downcase.split('/').intersect?(IGNORED_EVAL_ENTRIES)
      end

      # Lists the files of a skill or an eval. In a directory that
      # holds the whole project only +own+ counts, or every saved report would look like an edit.
      # A directory that does not exist has none: a pack may list a skill that is not there.
      #
      # @param path [String] The skill or eval directory.
      # @param own [Array<String>] The files that belong to every skill or eval.
      # @param flags [Integer] Flags for Dir.glob; without them hidden files are left out.
      # @return [Array<String>] Paths relative to the directory.
      def files_of(path, own, flags = 0)
        return [] unless File.directory?(path)
        return own if project_prefix.start_with?(File.join(File.realpath(path), '').b)

        Dir.glob('**/*', flags, base: path).sort
      end

      # @param directory [String] Where the files are.
      # @param names [Array<String>] Paths relative to it; those that are not readable files are skipped.
      # @return [String] One digest over the names and the bytes of the files.
      def fingerprint(directory, names)
        digests = names.filter_map do |name|
          file = File.join(directory, name)
          [name, Digest::SHA256.file(file).hexdigest] if File.file?(file) && File.readable?(file)
        end
        digest_of(digests)
      end

      # Hashes each name first, so that no name can look like the start of the next pair.
      #
      # @param pairs [Array<Array(String, String)>] Names and the digests of their contents.
      # @return [String] SHA-256 as hexadecimal.
      def digest_of(pairs)
        Digest::SHA256.hexdigest(pairs.map { |name, digest| Digest::SHA256.hexdigest(name) + digest }.join)
      end
    end
  end
end
