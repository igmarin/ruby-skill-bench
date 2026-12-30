# frozen_string_literal: true

require_relative '../project_file'

module SkillBench
  module Commands
    # Handles the `skill-bench skill new` command
    class SkillNew
      # Run the skill new command
      # @param name [String] Skill name
      # @param mode [String] "simple", "advanced", or "rails"
      # @param template [String] Rails template type (service_object, concern, active_record_model)
      # @param force [Boolean] Whether to overwrite existing files
      # @return [Array<String>] The paths of the files it creates
      # @raise [ArgumentError] if the name is empty, absolute, has a backslash or has a `.` or `..` segment,
      #   mode or template is invalid, a file exists and force is false, or a symlink leads out
      #   of the project
      def self.run(name:, mode: 'simple', template: 'service_object', force: false)
        validate_name!(name)
        skill_path = File.join('skills', name)
        targets = ['SKILL.md', *ruby_file(mode, template)].map { |file| File.join(skill_path, file) }
        existing = targets.select { |path| File.exist?(path) }
        raise ArgumentError, "#{existing.join(', ')} already exists. Use --force to overwrite." if existing.any? && !force

        ProjectFile.check!(*targets)
        files = [create_simple_skill(skill_path, name)]

        case mode
        when 'advanced' then files << create_advanced_skill(skill_path, name)
        when 'rails' then files << create_rails_skill(skill_path, name, template)
        end
        files
      end

      # Refuses a name that is empty, has a backslash, is absolute or has a `.` or
      # `..` segment, each of which would write somewhere unintended.
      # @param name [String] The skill name
      # @raise [ArgumentError] when the name is empty, contains a backslash, is
      #   absolute or has a `.` or `..` segment
      def self.validate_name!(name)
        raise ArgumentError, "Invalid name: #{name.inspect}. A name may not be empty or contain a backslash." if name.empty? || name.include?('\\')

        return unless name.start_with?('/') || name.split('/').intersect?(['.', '..'])

        raise ArgumentError, "Invalid name: #{name.inspect}. A name may not be absolute or contain a '.' or '..' segment."
      end
      private_class_method :validate_name!

      # Names the Ruby file a mode writes next to SKILL.md.
      # @param mode [String] "simple", "advanced", or "rails"
      # @param template [String] Rails template type
      # @return [String, nil] File name, or nil when the mode writes none
      # @raise [ArgumentError] if mode or template is invalid
      def self.ruby_file(mode, template)
        case mode
        when 'simple' then nil
        when 'advanced' then 'skill.rb'
        when 'rails' then rails_file(template)
        else raise ArgumentError, "Invalid mode: #{mode}. Use 'simple', 'advanced', or 'rails'."
        end
      end
      private_class_method :ruby_file

      # Names the Ruby file a Rails template writes.
      # @param template [String] Rails template type
      # @return [String] File name
      # @raise [ArgumentError] if template is invalid
      def self.rails_file(template)
        RAILS_TEMPLATES.fetch(template) do
          raise ArgumentError, "Invalid template: #{template}. Use one of: #{RAILS_TEMPLATES.keys.join(', ')}."
        end
      end
      private_class_method :rails_file

      # Create a simple skill with SKILL.md
      # @param path [String] Skill directory path
      # @param name [String] Skill name
      # @return [String] The path of the file written
      def self.create_simple_skill(path, name)
        file = File.join(path, 'SKILL.md')
        ProjectFile.write(file, simple_skill_template(name))
        file
      end

      # Create an advanced skill with Ruby class
      # @param path [String] Skill directory path
      # @param name [String] Skill name
      # @return [String] The path of the file written
      def self.create_advanced_skill(path, name)
        file = File.join(path, 'skill.rb')
        ProjectFile.write(file, advanced_skill_template(name))
        file
      end

      # Generate simple skill template
      # @param name [String] Skill name
      # @return [String] Markdown template
      def self.simple_skill_template(name)
        <<~MARKDOWN
          # Skill: #{name}

          ## Description
          Add skill description here.

          ## Context
          Add context injection content here.

          ## Workflow
          Add workflow steps here.
        MARKDOWN
      end

      # Convert snake_case or kebab-case to CamelCase
      # @param string [String] String to convert
      # @return [String] CamelCase string
      def self.camelize(string)
        string.split(/[-_\s]+/).map(&:capitalize).join
      end

      # Generate advanced skill template
      # @param name [String] Skill name
      # @return [String] Ruby class template
      def self.advanced_skill_template(name)
        class_name = camelize(name)
        <<~RUBY
          # frozen_string_literal: true

          module SkillBench
            module Skills
              class #{class_name}
                def initialize; end

                def call
                  # Implement skill logic here
                end
              end
            end
          end
        RUBY
      end

      RAILS_TEMPLATES = {
        'service_object' => 'service.rb',
        'concern' => 'concern.rb',
        'active_record_model' => 'model.rb'
      }.freeze

      # Create a Rails skill using templates
      # @param path [String] Skill directory path
      # @param name [String] Skill name
      # @param template [String] Template type (service_object, concern, active_record_model)
      # @return [String] The path of the file written
      def self.create_rails_skill(path, name, template)
        file_name = rails_file(template)

        # Lazily load the scaffold generator so a normal `skill-bench run` does
        # not pull it (and its dependencies) in at boot.
        require_relative '../rails/skill_templates'
        content = Rails::SkillTemplates.public_send(template.to_sym, name)
        file = File.join(path, file_name)
        ProjectFile.write(file, content)
        file
      end
    end
  end
end
