# Evaluation

| File | Class | Purpose |
| --- | --- | --- |
| `runner.rb` | `Evaluation::Runner` | Judges one baseline output and one context output, then builds the `DeltaReport` |
| `generator.rb` | `Evaluation::Generator` | Writes an eval from a skill with an LLM, for `skill-bench eval generate` |

`Services::RunnerService` calls the runner. Batches are handled by `Services::BatchRunnerService`.
