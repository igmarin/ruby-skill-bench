# frozen_string_literal: true

require 'test_helper'

module SkillBench
  class ToolLogTest < Minitest::Test
    def test_records_name_main_argument_and_status_in_order
      log = build([
                    ['read_file', { path: 'app/a.rb' }, 'class A; end'],
                    ['write_file', { path: 'app/a.rb', content: 'SECRET BODY' }, 'Successfully wrote to app/a.rb'],
                    ['run_command', { command: 'rspec spec/a_spec.rb' }, "Exit Status: 1\nSTDOUT:\nfailed\n"]
                  ])

      assert_equal [
        { tool: 'read_file', argument: 'app/a.rb', status: 'success' },
        { tool: 'write_file', argument: 'app/a.rb', status: 'success' },
        { tool: 'run_command', argument: 'rspec spec/a_spec.rb', status: 'error, exit 1' }
      ], log
      refute_includes log.to_s, 'SECRET BODY'
    end

    def test_status_is_judged_per_tool
      statuses = build([
                         ['read_file', { path: 'app.log' }, 'Error: a line of a log file'],
                         ['read_file', { path: 'gone.rb' }, 'Error: File not found'],
                         ['write_file', { path: '../x' }, 'Error: Tool call failed: Path traversal attempt: ../x'],
                         ['run_command', { command: 'rspec' }, "Exit Status: 0\nSTDOUT:\n"],
                         ['run_command', { command: 'rspec' }, Tools::RunCommand::HOST_EXECUTION_REFUSED],
                         ['run_command', { command: 'rspec' }, 'Error: Command execution timed out after 5 seconds.']
                       ]).map { |entry| entry[:status] }

      assert_equal %w[success error error success error error], statuses
    end

    def test_tolerates_malformed_calls_and_hides_unknown_tool_names
      calls = [
        { 'id' => '1', 'function' => { 'name' => 'load_skill', 'arguments' => '{"path":"x"}' } },
        { 'id' => '2', 'function' => { 'name' => 'read_file', 'arguments' => '{broken' } },
        { 'id' => '3', 'function' => { 'name' => 'read_file', 'arguments' => nil } },
        { 'id' => '4' }
      ]
      log = Agent::ReactAgent::ToolLog.call(calls, [])

      assert_equal(['unknown tool', 'read_file', 'read_file', 'unknown tool'], log.map { |entry| entry[:tool] })
      assert(log.all? { |entry| entry[:argument] == '' })
    end

    def test_tolerates_binary_tool_output
      statuses = build([['read_file', { path: 'a.png' }, "\xFF"], ['run_command', { command: 'cat a.png' }, "Exit Status: 0\nSTDOUT:\n\xFF"]])
                 .map { |entry| entry[:status] }

      assert_equal %w[success success], statuses
    end

    private

    def build(rows)
      calls = rows.map { |name, arguments, _| { 'function' => { 'name' => name, 'arguments' => arguments.to_json } } }
      Agent::ReactAgent::ToolLog.call(calls, rows.map { |_, _, content| { role: 'tool', content: content } })
    end
  end
end
