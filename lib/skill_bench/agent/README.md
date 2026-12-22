# Agent

Runs the model in a loop of thought, tool call and observation. `Services::AgentSpawnerService` starts it inside a sandbox.

| File | Class | Purpose |
| --- | --- | --- |
| `react_agent.rb` | `Agent::ReactAgent` | Entry point |
| `react_agent/loop_runner.rb` | `LoopRunner` | Repeats steps until the agent finishes or reaches `max_iterations` |
| `react_agent/step.rb` | `Step` | One model call and its tool calls |
| `react_agent/conversation.rb` | `Conversation` | Tracks turns when the eval has follow-up messages |
| `react_agent/tool_executor.rb` | `ToolExecutor` | Runs tool calls and returns their results as messages |
| `react_agent/tool_log.rb` | `ToolLog` | Records each call for the judge, without its output |
| `runner.rb` | `Agent::Runner` | Not used by `skill-bench run` |
| `summary.rb` | `Agent::Summary` | Not used by `skill-bench run` |
