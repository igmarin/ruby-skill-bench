# SkillBench architecture

For contributors. To use the tool, start with the [README](../README.md).

SkillBench runs the same coding task twice: once without the skill (baseline) and once with it (context). A blind LLM judge scores each run separately. `DeltaReport` then decides pass or fail from the context total and the delta.

A run reads three things:

- the eval directory: `task.md`, `criteria.json` and optional `follow_ups.json`
- the skill's `SKILL.md`
- `skill-bench.json`, plus environment overrides

It writes `.skill-bench-trends.json` (and a `.bak` copy) in the current directory. Agents work in a temporary git sandbox that is deleted afterwards.

**Do not break this rule:** command execution on the host is fail-closed. `run_command` runs in a Docker container when the Docker daemon responds. Without a container it refuses, unless `allow_host_execution` is explicitly true.

## Components

```text
bin/skill-bench -> SkillBench::CLI
  init / skill / eval / validate
  compare -> Services::ComparisonRunner -> RunnerService, twice
  run     -> Commands::Run -> Services::RepeatRunnerService -> RunnerService
  run --all / --evals-dir -> Services::BatchRunnerService -> RepeatRunnerService per eval

Services::RunnerService
  EvalResolver, SkillResolverService, ProviderResolver, ContextLoaderService
  PromptBuilderService
  two agents at once:  AgentSpawnerService -> Execution::Sandbox + Agent::ReactAgent
  CostCalculator
  two judges at once:  Evaluation::Runner -> Judge::Prompt, Judge::Judge
  DeltaReport
  TrendRecorderService

Result -> OutputFormatter (human / json / junit / html)
```

Dependencies point inward: the CLI calls commands and services, services call agents, the judge and clients. Agents do not load eval config, and clients know nothing about evals. No CLI command calls a provider directly. `validate` creates a client only to list its missing settings, without a network call.

To add a provider or a command, follow [CONTRIBUTING.md](../CONTRIBUTING.md).

## Eval run lifecycle

The order for `skill-bench run <eval> --skill <name>`:

1. `SkillBench::CLI` picks the subcommand and calls `Cli::RunCommand`, which parses the flags. `--cache` sets `SKILL_BENCH_CACHE=1`.
2. `Commands::Run` calls `RepeatRunnerService`, which hands a single run straight to `RunnerService`.
3. `EvalResolver` loads the eval. A name containing `/` is used as a path; otherwise `evals/` is prepended.
4. `SkillResolverService` finds the skills: by path, by name, or through `Registry::PackResolver` with `--pack`.
5. `ProviderResolver` reads `./skill-bench.json` and the provider's environment variables. A missing or malformed file, or one without a `provider`, is a configuration error.
6. `ContextLoaderService` reads each skill's `SKILL.md`. It reads no other file in the skill directory; step 7 has one exception. Empty content is an error.
7. `PromptBuilderService` builds the baseline prompt, then the context prompt: the same text plus a skill section. For a `skill_bundle_xml` eval without a `source/` directory, that section also holds top-level files of the inferred skill directory, so they are sent to the provider. See [`Execution::ContextHydrator`](#executioncontexthydrator).
8. Both agents run concurrently, each in its own `Execution::Sandbox`. The mock provider skips the agents and the sandbox.
9. `CostCalculator` estimates USD from the tokens of the two agents. Step 10 adds the judge requests.
10. `Evaluation::Runner` judges both outputs concurrently, in separate requests. Neither judge gets the skill text or the other output.
11. `DeltaReport` computes the deltas. The verdict is `context_total >= pass_threshold AND total_delta >= minimum_delta`.
12. `TrendRecorderService` appends the result to `.skill-bench-trends.json`.
13. `Cli::ResultPrinter` prints the result and returns the exit code.

With `--runs N`, steps 3 to 11 repeat one after the other without the response cache. `MeanDeltaReport` merges the reports, and step 12 records one entry with the means.

### Failures

- A missing API key returns an error result before any agent starts.
- If an agent ends with a provider, network or Docker error, the run stops before judging.
- An agent that reaches `max_iterations` is marked `cut_off`. It is still judged, the result names it, and the run is not added to the trend history.
- A judge reply that cannot be parsed or has invalid scores is asked for once more, without the response cache. A second bad reply fails the run.
- Errors use `{ success: false, response: { error: { message: } } }`. A failed run also carries the `tokens` and `cost` used so far.

## Main classes

### `Execution::Sandbox`

Copies the eval directory into a temporary directory, creates a git repository and starts the container. `Execution::SandboxRepository` runs git.

- It leaves out the root `criteria.json`, `follow_ups.json` and `metadata.json`, so the agent cannot read the rubric or later messages. The same names in subfolders are copied as fixtures.
- The diff uses a copy of the git directory outside the sandbox. **Do not run host git on the sandbox's own `.git`:** the agent can write to it.
- It never copies a `.git` entry, and it rejects symlinks that point outside the eval.
- It builds the `evaluator-sandbox:<VERSION>` image when it is missing. A failed build is a run error, not a fallback to the host.
- `Tools::RunCommand`, not the sandbox, enforces the command allowlist.

See [docker.md](docker.md) for the image and container settings.

### `Agent::ReactAgent`

Loops over thought, tool call and observation, up to `config.max_iterations` steps (default 25). With follow-up messages the limit covers the whole conversation. The tools are `read_file`, `write_file` and `run_command`. The file tools run in the host process and are limited to the sandbox directory.

### `Evaluation::Runner` and the judge

`Judge::EvidenceSections` gives each judge the final message, the diff, files left under `.git` and the tool log in separate fenced sections. `Services::SkillBlinder` removes skill names and failed reads of skill files from the log and the `.git` paths. See [blind-comparisons.md](blind-comparisons.md).

### `Clients::BaseClient` and `ProviderRegistry`

`BaseClient` handles HTTP, retries and response parsing. Each provider registers itself in `ProviderRegistry`. An unknown name gets `NullClient`. Requests time out after 120 seconds and get at most three attempts.

### Provider settings and the `Config` store

The agents and the judge use the same provider settings.

- The agents use `Models::Provider#merged_config`: `SKILL_BENCH_<PROVIDER>_<SETTING>`, then `<PROVIDER>_<SETTING>`, then the `config` block of `./skill-bench.json`. If none of these names a model, it uses the model in the `Config` store, which can come from `~/skill-bench.json`, then the provider's default in `ProviderSchemas`.
- `Services::JudgeParamsBuilder` passes the same key, model, provider name and transport settings, such as `base_url`, to the judge.

The `Config` store is layered: defaults, `~/skill-bench.json`, `./skill-bench.json`, then the variables listed in `Config::EnvOverrides`. It also supplies shared settings such as `allowed_commands`. The home file cannot set the provider or the API key of a run.

See [configuration.md](configuration.md) for the settings that reach both.

### `Execution::ContextHydrator`

Inlines files as XML, only for evals whose `metadata.json` has `"context_mode": "skill_bundle_xml"`. It reads the eval's `source/` directory into both prompts. Without one, it reads the inferred skill directory into the context prompt only. Only top-level `.md`, `.rb`, `.json`, `.yml`, `.yaml` and `.txt` files are read. Symlinks and files over 50,000 bytes are skipped. If the total exceeds 1,000,000 bytes, or the directory is outside the current directory, nothing is inlined. `PromptBuilderService` warns on stderr about everything left out.

### Two output formatters

`SkillBench::OutputFormatter` prints results for the user. `Services::OutputFormatter` prepares a run's evidence for the judge.

## Source map

| Concept | File |
| --- | --- |
| CLI dispatch | `lib/skill_bench/cli.rb` |
| Single eval | `lib/skill_bench/services/runner_service.rb` |
| Repeated eval | `lib/skill_bench/services/repeat_runner_service.rb` |
| Agent and judge prompts | `lib/skill_bench/services/prompt_builder_service.rb`, `lib/skill_bench/judge/prompt.rb` |
| Blind judging | `lib/skill_bench/evaluation/runner.rb` |
| Verdict | `lib/skill_bench/delta_report.rb` |
| Sandbox and container | `lib/skill_bench/execution/sandbox.rb` |
| Command checks | `lib/skill_bench/tools/run_command.rb` |
| Limits and blocklist | `lib/skill_bench/constants.rb` |
| Agent settings | `lib/skill_bench/models/provider.rb` |
| Config store | `lib/skill_bench/config.rb` |
| Provider list and default models | `lib/skill_bench/clients/provider_schemas.rb` |

For the other files, see [`lib/skill_bench/README.md`](../lib/skill_bench/README.md) and the READMEs it links to.

## Code that `skill-bench run` does not use

These classes are still in the tree. Do not extend them:

- `SkillBench::Runner`, `EvaluateCommand` and `Task::Evaluator`, all marked `@deprecated`
- `Agent::Runner`, `Agent::Summary` and `Task::FileReader`
- `HistoryRecorder`, `Interactive` and `Migration::ProviderMigrator`
- `Services::OptionParserService`, `ResultPrinterService`, `JudgeScoreParserService`, `OutputPersistenceService` and `SourcePathResolverService`
