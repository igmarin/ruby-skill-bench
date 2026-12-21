# frozen_string_literal: true

module SkillBench
  module Services
    # Hides the skill's identity in the evidence sent to the judge.
    #
    # A visible redaction mark would appear in one run only and give that run away,
    # so names are removed without a trace. The same rules apply to both runs.
    class SkillBlinder
      # @param skills [Array<SkillBench::Models::Skill>] The skills under test.
      # @param task [String] The task text. Hyphenated or underscored names it mentions are known to both runs and stay.
      def initialize(skills: [], task: '')
        @files = skills.flat_map { |skill| files_in(skill.path.to_s) }.uniq
        names = skills.flat_map { |skill| [skill.name, skill.path].map { |value| File.basename(value.to_s) } }.uniq
        # A one-word name is often an ordinary word in the task, so its mention there exempts nothing.
        @names = names.reject { |name| name.empty? || (compound?(name) && task.downcase.include?(name.downcase)) }
      end

      # Whether a tool-log entry is a failed attempt to open one of the skill's files.
      #
      # Only an agent that read the skill knows those paths. Successful calls are kept:
      # the file was in the sandbox, so both runs could reach it.
      #
      # @param entry [Hash] Entry with :tool, :argument and :status.
      # @return [Boolean] true when the entry must be left out of the log.
      def reveals_skill?(entry)
        return false if entry[:status] == 'success'

        # A failing command can name a spec that also exists in the skill, so only match its docs and scripts.
        files = entry[:tool] == 'read_file' ? @files : @files.grep(%r{\.md\z|\Ascripts/}i)
        paths = entry[:argument].split(/[\s'"]+/)
        files.any? { |file| paths.any? { |path| path == file || path.end_with?("/#{file}") } }
      end

      # Removes skill names from a path or command.
      #
      # @param text [String] The path or command.
      # @return [String] The text without skill names.
      def neutralize(text)
        @names.reduce(text) do |result, name|
          escaped = Regexp.escape(name)
          # A one-word name such as "rspec" is also an ordinary word: only treat it as a skill directory.
          next result.gsub(%r{skills/#{escaped}(?:/|(?![\w-]))|(?<=\.git/)#{escaped}/}i, '') unless compound?(name)

          result.gsub(%r{skills/#{escaped}(?:/|(?![\w-]))|(?<![\w-])#{escaped}/}i, '').gsub(/(?<![\w-])#{escaped}(?![\w-])/i, 'file')
        end
      end

      private

      # Whether a name is distinctive enough to match anywhere.
      #
      # @param name [String] The skill name.
      # @return [Boolean] true for hyphenated or underscored names.
      def compound?(name)
        name.match?(/[-_]/)
      end

      # Lists the files a skill ships, relative to its directory.
      #
      # @param dir [String] The skill directory.
      # @return [Array<String>] Relative file paths.
      def files_in(dir)
        return [] unless File.directory?(dir)

        Dir.glob('**/*', base: dir).select { |file| File.file?(File.join(dir, file)) }
      end
    end
  end
end
