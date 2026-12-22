# Services

Small classes, most with a `.call` method. Some have other entry points, such as `PromptBuilderService.build_baseline` and `.build_context`, or `.format` on `SummaryFormatter` and the other formatters. The YARD comments in each file describe the methods, arguments and return values. Some services return `{ success:, response: }`, others a plain value, so check before you use one.

## Running an eval

| File | Purpose |
| --- | --- |
| `runner_service.rb` | Runs one eval from start to verdict |
| `repeat_runner_service.rb` | Repeats it for `--runs N` and merges the results |
| `batch_runner_service.rb` | Runs every eval in a directory, two at a time unless the caller passes `threads:` |
| `eval_resolver.rb` | Loads an eval by name or path |
| `skill_resolver_service.rb` | Finds skills by name, by path or in a pack |
| `skill_resolver.rb` | Finds one local skill and checks path boundaries |
| `provider_resolver.rb` | Loads the provider and its settings |
| `context_loader_service.rb` | Reads and joins the `SKILL.md` files |
| `prompt_builder_service.rb` | Builds the baseline and context prompts |
| `agent_spawner_service.rb` | Runs one agent in a sandbox and collects its evidence |
| `response_cache.rb` | In-memory cache of model replies for `--cache` |
| `cost_calculator.rb` | Estimates cost from tokens and model |
| `trend_recorder_service.rb` | Records the result in the trend history |
| `error_response_builder.rb` | Builds the result of a failed run |

## Preparing the judge's input

| File | Purpose |
| --- | --- |
| `output_formatter.rb` | Turns a run's evidence into text for the judge |
| `tool_log_formatter.rb` | Formats the tool log |
| `skill_blinder.rb` | Removes signs of the skill from the log and `.git` paths |
| `judge_params_builder.rb` | Passes the API key, model, provider and URL settings to the judge |

## Printing results

| File | Purpose |
| --- | --- |
| `delta_table_formatter.rb` | Score table and verdict |
| `run_spread_formatter.rb` | Mean, minimum and maximum over repeated runs |
| `iteration_formatter.rb` | The agents' steps |
| `feedback_generator.rb` | What went well, what went wrong and advice |
| `json_formatter.rb`, `junit_formatter.rb`, `html_formatter.rb` | The other output formats |
| `summary_formatter.rb` | JSON summary of a batch |
| `formatting_helpers.rb` | Shared text helpers |

## Comparing two skill variants

| File | Purpose |
| --- | --- |
| `compare_option_parser.rb` | Parses the options of `compare` |
| `variant_parser.rb` | Reads `pack:<name>` or a path |
| `variant_resolver.rb` | Finds the skill directory of a variant |
| `manifest_finder.rb` | Finds `registry.json` |
| `comparison_runner.rb` | Runs the eval once per variant |
| `comparison_reporter.rb` | Prints the comparison table |
| `exit_code_calculator.rb` | Exit code of `compare` |

## Templates

`template_registry.rb` returns ready-made `task.md`, `criteria.json` and `SKILL.md` text for common Rails patterns. The text is in `template_registry/category_data.rb`. No command uses it. See [docs/testing-guide.md](../../../docs/testing-guide.md#generating-evals-from-ruby) for its Ruby API.

## Not loaded by the gem

Old code that no CLI command uses. Requiring `skill_bench` does not load it: `option_parser_service.rb`, `judge_score_parser_service.rb`, `result_printer_service.rb`, `output_persistence_service.rb`, `source_path_resolver_service.rb`.
