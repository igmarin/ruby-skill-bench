# frozen_string_literal: true

require 'json'

module SkillBench
  module Models
    # Loads the optional follow-up user messages of an eval.
    class FollowUps
      # Name of the file in the eval directory: a JSON array of strings.
      FILENAME = 'follow_ups.json'

      # Loads the messages in the order they are sent.
      #
      # @param eval_path [String, Pathname] Path to the eval directory
      # @return [Array<String>] The messages, or an empty array when the file doesn't exist
      # @raise [RuntimeError] if the file is not a JSON array of non-blank strings
      def self.load(eval_path)
        file = File.join(eval_path, FILENAME)
        return [] unless File.exist?(file)

        messages = JSON.parse(File.read(file))
        valid = messages.is_a?(Array) && messages.all? { |message| message.is_a?(String) && !message.strip.empty? }
        raise "Failed to load #{FILENAME}: expected a JSON array of non-blank strings" unless valid

        messages
      rescue JSON::ParserError => e
        raise "Failed to load #{FILENAME}: #{e.message}"
      end
    end
  end
end
