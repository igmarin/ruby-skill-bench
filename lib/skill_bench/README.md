# `SkillBench`

[docs/architecture.md](../../docs/architecture.md) explains how a run uses these parts.

## Directories

| Directory | Contents |
| --- | --- |
| [`agent/`](agent/README.md) | The agent loop |
| [`cli/`](cli/README.md) | Option parsing, help and result printing |
| [`clients/`](clients/README.md) | LLM provider clients |
| [`commands/`](commands/README.md) | What `init`, `run`, `skill new` and `eval new` do |
| `config/` | The layers behind `Config`: defaults, JSON files, environment variables |
| [`evaluation/`](evaluation/README.md) | Judging a run and generating evals |
| [`execution/`](execution/README.md) | Sandbox, Docker image and file inlining |
| `history_recorder/` | Not used by `skill-bench run` |
| [`judge/`](judge/README.md) | Judge prompt, call and reply |
| [`migration/`](migration/README.md) | Not used by any command |
| [`models/`](models/README.md) | Config, provider, eval and skill |
| [`rails/`](rails/README.md) | Templates for `skill new --mode rails` |
| `registry/` | Finding skills in packs (`--pack`) |
| [`services/`](services/README.md) | The steps of a run, output formats and comparison |
| [`task/`](task/README.md) | Finding eval directories |
| `tools/` | The agent's tools: `read_file`, `write_file` and `run_command` |
| `trend_tracker/` | Reading and writing `.skill-bench-trends.json` |

## Files

| File | Purpose |
| --- | --- |
| `cli.rb` | Picks the subcommand |
| `client.rb` | Calls the client of the chosen provider |
| `config.rb` | Shared settings, layered from defaults, JSON files and the environment |
| `constants.rb` | Timeouts, size limits and the command blocklist |
| `criteria.rb`, `dimension.rb` | The scoring rules in `criteria.json` |
| `delta_report.rb` | Scores, deltas and verdict of one run |
| `mean_delta_report.rb` | The same over `--runs N` |
| `error_logger.rb` | Logs a message and the first five backtrace lines |
| `output_formatter.rb` | Prints a result as human text, JSON, JUnit or HTML |
| `package_verifier.rb` | Checks the built gem's files for `rake package:verify` |
| `trend_tracker.rb` | Records results and compares them with earlier runs |
| `version.rb` | Gem version |
| `agent.rb`, `evaluation.rb`, `execution.rb`, `judge.rb`, `task.rb`, `tools.rb` | Entry files of the directories above |
| `evaluate_command.rb`, `history_recorder.rb`, `interactive.rb`, `runner.rb` | Not used by `skill-bench run` |
