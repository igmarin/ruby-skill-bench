# Judge

Scores one agent output against the criteria. The judge does not see the skill or the other run. See [docs/blind-comparisons.md](../../../docs/blind-comparisons.md).

| File | Class | Purpose |
| --- | --- | --- |
| `prompt.rb` | `Judge::Prompt` | Builds the prompt from the task, criteria and evidence |
| `evidence_sections.rb` | `Judge::EvidenceSections` | Puts the final message or conversation, diff, `.git` files and tool log in fenced sections |
| `judge.rb` | `Judge::Judge` | Calls the model: `Judge.call(prompt:, client_params: {})` |
| `response.rb` | `Judge::Response` | Parses and checks the scores in the reply |
| `variance.rb` | `Judge::Variance` | Mean, standard deviation and spread of repeated totals |

The replies in `test/fixtures/judge_traces/` must keep parsing.
