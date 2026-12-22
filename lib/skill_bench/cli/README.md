# CLI

Each class parses the options of one subcommand and returns an exit code. `cli.rb`, one level up, picks the class.

| File | Handles |
| --- | --- |
| `init_command.rb` | `init` |
| `run_command.rb` | `run`, for one eval or a batch |
| `compare_command.rb` | `compare` |
| `skill_command.rb` | `skill new` |
| `eval_command.rb` | `eval`, dispatched through `eval/` |
| `eval/eval_command_registry.rb` | Maps `new` and `generate` to their classes |
| `eval/eval_commands.rb` | The `eval` actions |
| `eval/eval_options.rb` | Their options |
| `validate_command.rb` | `validate` and its alias `doctor` |
| `help_printer.rb` | `help` |
| `result_printer.rb` | Output and exit code of one result |
| `batch_result_printer.rb` | Output and exit code of a batch |

## Exit codes

| Code | Meaning |
| --- | --- |
| `0` | The eval passed, the command succeeded, or help was requested |
| `1` | The eval failed, or there was an error |
| `130` | Interrupted with Ctrl-C (set in `bin/skill-bench`) |

`compare` currently returns `1` even when both variants pass. Read its table instead.

Commands return the code and never call `exit`, so tests can call them directly:

```ruby
assert_equal 1, SkillBench::Cli::RunCommand.call([])
```

An `-h` handler prints its help and raises `SkillBench::HelpRequested`. Rescue it before `StandardError` and return `0`.

To add a command, follow [CONTRIBUTING.md](../../../CONTRIBUTING.md#add-a-command).
