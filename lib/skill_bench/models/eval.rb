# frozen_string_literal: true

require 'json'
require 'pathname'
require_relative '../criteria'
require_relative 'follow_ups'

module SkillBench
  module Models
    # Represents an evaluation scenario
    class Eval
      attr_reader :name, :path, :criteria, :source_code, :metadata

      # Every user message of the eval, in the order sent: the task, then the follow-ups.
      #
      # @return [Array<String>]
      attr_reader :user_messages

      # @param name [String] Eval name
      # @param path [String] Path to eval directory
      # @param task [String] Task description from task.md
      # @param criteria [Hash] Criteria from criteria.json
      # @param source_code [String] Source code to evaluate
      # @param metadata [Hash] Metadata from metadata.json
      # @param follow_ups [Array<String>] User messages sent after the task, from follow_ups.json
      def initialize(name:, path:, task: '', criteria: {}, source_code: '', metadata: {}, follow_ups: [])
        @name = name
        @path = path
        @criteria = criteria
        @source_code = source_code
        @metadata = metadata
        @user_messages = [task, *follow_ups]
      end

      # @return [String] Task description from task.md
      def task
        user_messages.first
      end

      # @return [Array<String>] User messages sent after the task, from follow_ups.json
      def follow_ups
        user_messages.drop(1)
      end

      # Load an eval from a directory
      # @param dir_path [String] Path to eval directory
      # @return [SkillBench::Models::Eval] Loaded eval instance
      # @raise [Errno::ENOENT] if eval directory does not exist
      # @raise [RuntimeError] if criteria.json, follow_ups.json or metadata.json is invalid
      def self.load(dir_path)
        path = Pathname.new(dir_path)
        raise Errno::ENOENT, "Eval directory not found: #{dir_path}" unless path.exist?

        name = path.basename.to_s
        task = load_task(path)
        criteria = load_criteria(path)
        metadata = load_metadata(path)
        # Read once, so an invalid file fails before any tokens are spent and both agents get the same messages.
        follow_ups = FollowUps.load(path)

        new(name: name, path: dir_path, task: task, criteria: criteria, metadata: metadata, follow_ups: follow_ups)
      end

      # Checks the optional JSON files of an eval without loading the rest of it.
      # @param dir_path [String] Path to eval directory
      # @return [Array<String>] Names of the files that exist
      # @raise [RuntimeError, JSON::ParserError] if one of them is invalid
      def self.check_optional_files(dir_path)
        path = Pathname.new(dir_path)
        FollowUps.load(path)
        load_metadata(path)

        [FollowUps::FILENAME, 'metadata.json'].select { |file| path.join(file).exist? }
      end

      # Load task description from task.md
      # @param path [Pathname] Path to eval directory
      # @return [String] Task description or empty string if file doesn't exist
      def self.load_task(path)
        task_md = path.join('task.md')
        task_md.exist? ? File.read(task_md) : ''
      end

      # Load evaluation criteria from criteria.json
      # @param path [Pathname] Path to eval directory
      # @return [SkillBench::Criteria] Parsed criteria or empty criteria if file doesn't exist
      # @raise [RuntimeError] if JSON is malformed or criteria validation fails
      def self.load_criteria(path)
        criteria_json = path.join('criteria.json')
        return SkillBench::Criteria.empty unless criteria_json.exist?

        result = SkillBench::Criteria.call(path: criteria_json.to_s)
        response = result[:response]
        return response[:criteria] if result[:success]

        raise "Failed to load criteria: #{response[:error][:message]}"
      end

      # Load metadata from metadata.json
      # @param path [Pathname] Path to eval directory
      # @return [Hash] Parsed metadata or empty hash if file doesn't exist
      # @raise [JSON::ParserError] if JSON is malformed; the message names the file
      # @raise [RuntimeError] if the file holds no JSON object
      def self.load_metadata(path)
        metadata_file = path.join('metadata.json')
        return {} unless metadata_file.exist?

        metadata = JSON.parse(File.read(metadata_file))
        # A lone string has always been accepted and ignored.
        return metadata if metadata.is_a?(Hash) || metadata.is_a?(String)

        raise 'Failed to load metadata.json: expected a JSON object'
      rescue JSON::ParserError => e
        raise JSON::ParserError, "Failed to load metadata.json: #{e.message}"
      end

      private_class_method :load_task, :load_criteria, :load_metadata
    end
  end
end
