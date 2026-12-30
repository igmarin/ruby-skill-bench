# frozen_string_literal: true

require 'json'
require_relative '../project_file'

module SkillBench
  module Commands
    # Handles the `skill-bench eval new` command
    class EvalNew
      # Allowed runtime values for eval scaffolding.
      ALLOWED_RUNTIMES = %w[ruby rails].freeze

      # Run the eval new command
      # @param name [String] Eval name
      # @param runtime [String] "ruby" or "rails" (default: ruby)
      # @param force [Boolean] Whether to overwrite existing files
      # @return [Array<String>] The paths of the files it creates
      # @raise [ArgumentError] if the name is empty, absolute, has a backslash or has a `.` or `..` segment,
      #   runtime is not in ALLOWED_RUNTIMES, a file exists and force is false, or a symlink leads out
      #   of the project
      def self.run(name:, runtime: 'ruby', force: false)
        validate_name!(name)
        raise ArgumentError, "Unsupported runtime '#{runtime}'. Allowed: #{ALLOWED_RUNTIMES.join(', ')}" unless ALLOWED_RUNTIMES.include?(runtime)

        eval_path = File.join('evals', name)
        targets = ['task.md', 'criteria.json', *('rails_helper.rb' if runtime == 'rails')].map { |file| File.join(eval_path, file) }
        existing = targets.select { |path| File.exist?(path) }
        raise ArgumentError, "#{existing.join(', ')} already exists. Use --force to overwrite." if existing.any? && !force

        ProjectFile.check!(*targets)

        files = [create_task_md(eval_path, name), create_criteria_json(eval_path, runtime)]
        files << create_rails_files(eval_path, name) if runtime == 'rails'
        files
      end

      # Refuses a name that is empty, has a backslash, is absolute or has a `.` or
      # `..` segment, each of which would write somewhere unintended.
      # @param name [String] The eval name
      # @raise [ArgumentError] when the name is empty, contains a backslash, is
      #   absolute or has a `.` or `..` segment
      def self.validate_name!(name)
        raise ArgumentError, "Invalid name: #{name.inspect}. A name may not be empty or contain a backslash." if name.empty? || name.include?('\\')

        return unless name.start_with?('/') || name.split('/').intersect?(['.', '..'])

        raise ArgumentError, "Invalid name: #{name.inspect}. A name may not be absolute or contain a '.' or '..' segment."
      end
      private_class_method :validate_name!

      # Create task.md for the eval
      # @param path [String] Eval directory path
      # @param name [String] Eval name
      # @return [String] The path of the file written
      def self.create_task_md(path, name)
        file = File.join(path, 'task.md')
        ProjectFile.write(file, task_template(name))
        file
      end

      # Create criteria.json for the eval
      # @param path [String] Eval directory path
      # @param runtime [String] Runtime type
      # @return [String] The path of the file written
      def self.create_criteria_json(path, runtime)
        criteria = default_criteria(runtime)
        file = File.join(path, 'criteria.json')
        ProjectFile.write(file, JSON.pretty_generate(criteria))
        file
      end

      # Generate task.md template
      # @param name [String] Eval name
      # @return [String] Markdown template
      def self.task_template(name)
        <<~MARKDOWN
          # Eval: #{name}

          ## Task
          Describe the task for the agent here.

          ## Success Criteria
          Define what constitutes a successful completion.
        MARKDOWN
      end

      # Generate default criteria hash.
      #
      # @param runtime [String] Runtime type.
      # @return [Hash] Criteria configuration in the new format.
      def self.default_criteria(runtime)
        {
          context: "Evaluate #{runtime} task",
          dimensions: [
            { name: 'correctness', max_score: 30 },
            { name: 'skill_adherence', max_score: 25 },
            { name: 'code_quality', max_score: 20 },
            { name: 'test_coverage', max_score: 15 },
            { name: 'documentation', max_score: 10 }
          ],
          pass_threshold: 70,
          minimum_delta: 10
        }
      end

      # Create Rails-specific files for the eval
      # @param path [String] Eval directory path
      # @param _name [String] Eval name
      # @return [String] The path of the file written
      def self.create_rails_files(path, _name)
        file = File.join(path, 'rails_helper.rb')
        ProjectFile.write(file, "require 'rails_helper'\n")
        file
      end
    end
  end
end
