# frozen_string_literal: true

require 'json'

module SkillBench
  module Agent
    class ReactAgent
      # Records which tools a step called, on what, and whether each call worked.
      #
      # Entries never carry tool output or written content, only the main argument.
      class ToolLog
        # The argument that says what each tool acted on.
        MAIN_ARGUMENTS = { 'read_file' => 'path', 'write_file' => 'path', 'run_command' => 'command' }.freeze

        # Every way read_file can fail. File contents that merely start with "Error:" do not match.
        READ_ERROR = /\AError(?: reading file: |: (?:File not found\z|File is not readable\z|Invalid path\. |Tool call failed: ))/

        # How each tool's result text shows success or failure.
        STATUS_CHECKS = {
          'read_file' => ->(content) { content.match?(READ_ERROR) ? 'error' : 'success' },
          'write_file' => ->(content) { content.start_with?('Successfully wrote') ? 'success' : 'error' },
          # Refused and timed-out commands have no exit code.
          'run_command' => lambda do |content|
            exit_code = content[/\AExit Status: (\d+)$/, 1]
            next 'error' unless exit_code

            exit_code == '0' ? 'success' : "error, exit #{exit_code}"
          end
        }.freeze

        # Builds one entry per tool call.
        #
        # @param tool_calls [Array<Hash>] The tool calls requested by the LLM.
        # @param tool_results [Array<Hash>] The tool messages, in the same order.
        # @return [Array<Hash>] Entries with :tool, :argument and :status.
        def self.call(tool_calls, tool_results)
          tool_calls.zip(tool_results).map do |tool_call, tool_result|
            name = tool_call.dig('function', 'name')
            content = (tool_result || {}).values_at(:content, 'content').compact.first.to_s.scrub
            check = STATUS_CHECKS[name]
            {
              tool: check ? name : 'unknown tool',
              argument: main_argument(name, tool_call.dig('function', 'arguments')),
              status: check ? check.call(content) : 'error'
            }
          end
        end

        # Reads the main argument of a call, tolerating malformed JSON.
        #
        # @param name [String, nil] The tool name.
        # @param arguments [String] The arguments as JSON.
        # @return [String] The argument, or an empty string when it is missing.
        def self.main_argument(name, arguments)
          parsed = JSON.parse(arguments)
          parsed.is_a?(Hash) ? parsed[MAIN_ARGUMENTS[name]].to_s : ''
        rescue JSON::ParserError, TypeError
          ''
        end
        private_class_method :main_argument
      end
    end
  end
end
