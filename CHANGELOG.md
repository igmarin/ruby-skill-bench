# Changelog

All notable changes to `ruby-skill-bench` will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [2.3.0] - 2026-12-30

### Breaking Changes
This ships in a minor release, not in 3.0, because names with `..` wrote outside the project, and empty or `.` names wrote into the `skills/` or `evals/` folder itself. Some harmless spellings, such as `./x`, are refused too. Check scripts that call `skill new` or `eval new`.

- `skill new` and `eval new` refuse a name that is empty, absolute, contains a backslash or contains a `.` or `..` segment. Before, `skill new ../../x` and `eval new ../../x` wrote outside the project and exited 0, and an absolute path nested silently: `eval new /tmp/x` created `evals/tmp/x`, and `eval new .` wrote `evals/task.md`, which made `run --all` skip every other eval. A relative nested name (`group/my-eval`) and a name like `v1..2` still work. (#212)

### Added
- The README defines skill, eval, baseline run, context run, dimension, delta, verdict and pack before the Quickstart, and says that the `context` field of `criteria.json` and the `context_mode` setting are not the context run. (#230)
- The README says what a major version protects: the commands, exit codes, file and output formats, environment variables, GitHub Action and four Ruby constants. Everything else is internal. A test keeps the constants in step with the scripts in `examples/`. (#222)
- Each new entry in `.skill-bench-trends.json` records the provider, the model, the gem version, a schema version, and fingerprints of the skill files and of the eval files. (#210)
- `run --format json`, `run --all --format json` and `--summary` include `model`, `gem_version` and `schema_version`. The other keys stay the same. (#210)
- `run --all` shows the baseline total, context total and delta of each eval, and the batch JSON has an `evals` list with the verdict and scores of each eval. The other JSON keys are unchanged. (#214)

### Changed
- Warn on stderr about unknown top-level and config keys in skill-bench.json, including the home file; suggest similar known keys and never print their values. Unknown keys remain ignored and exit codes are unchanged.
- `ruby` can run inside the Docker container when it is in `allowed_commands`, so the bundled evals with starting code can run their tests. Without Docker it is still refused, even with `allow_host_execution`, and every other command on the blocklist stays blocked. If your config already lists `ruby` in `allowed_commands`, it starts running inside the container after you upgrade; remove it from the list if you do not want that. (#208)
- Trends start again after the upgrade: the first run of each eval prints no `TREND` line. Entries from 2.2.2 and older do not record the provider, the model or the eval's contents, so a comparison with them could mix two models. They stay in the file, unchanged, and are not used. (#210)
- The README Quickstart is one numbered path from the install to a first real result. It links to a complete skill, task and criteria to paste before the first run, and no longer says that `run` ends with the verdict line: the judge's feedback follows it. (#227)
- `skill new` and `eval new` print the path of every file they create, one per line after the `Created skill:` or `Created eval:` line. (#212)
- A JUnit failure without an error names the context score, threshold, delta, minimum delta and provider. Before, it named only the score, so a missed minimum delta was not visible. Update any tool that matches on the old message, such as `Score: 80`. (#214)

### Fixed
- A batch run no longer loses its report when an eval path is not UTF-8, for example with a non-ASCII `--evals-dir` under `LC_ALL=C`. Before, the JSON report, and the text lines with `--runs`, ended in an encoding error. JUnit test case names no longer contain control characters or invalid bytes. (#214)
- `TREND` compares a run only with runs of the same eval and skill directories, provider, model and eval files. Before, it compared mock runs with real ones and one model with another. (#210)
- `run e1`, `run evals/e1` and `run --all` share one trend history, and so do `--skill s1` and `--skill skills/s1`. Before, each spelling had its own. (#210)
- `judge_variance` and the `JUDGE` line cover only runs of the current version of the skill. Before, runs from before an edit were counted too. On the first run after an edit, `n` is 1 and `mean`, `stddev` and `spread` are `null`. (#210)
- Gemini now uses `base_url` and `request_path`, and Ollama uses `request_path`. Before, they were ignored without a warning, so a Gemini request meant for a gateway went straight to Google, with the key. `GEMINI_BASE_URL`, `SKILL_BENCH_GEMINI_BASE_URL` and `providers.<name>.request_path`, also in the home file, take effect now too. Before you upgrade, remove gateway settings left over from another provider or tool. (#219)
- An empty or blank `base_url` or `request_path` counts as unset, so the provider's default address is used. Before, OpenAI and other providers failed on an empty value. (#219)
- `max_execution_time` now covers a command's output too, so a background process that holds the output open no longer makes a command run past the limit. On a timeout, every process in the command's process group is stopped, and in a container the command has the same time limit inside the container. (#218)
- Code that uses the gem without the CLI now gets its configuration on first use: defaults, `~/skill-bench.json`, `./skill-bench.json`, then environment variables. Before, the files were ignored unless `Config.reset` was called, so a missing key was reported for OpenAI whatever provider was configured. Settings such as `allowed_commands` and `allow_host_execution` in those files now apply there too. (#253)
- `eval generate` refuses a `skill-bench.json` that `run` refuses, with the same message. Before, a file without a `provider` gave the generic template and reported success. Without a `skill-bench.json`, or with `mock`, it still writes the generic template and makes no request. (#254)
- A reply that the provider cut off or filtered now fails the run with `Model stopped: <reason>`, for example `length` or `content_filter`, with every provider. Before, only Anthropic did this; with the others the partial reply was scored and added to the trend history. Its tokens still count, and a cut-off judge reply is asked for once more, except with Anthropic. (#209)

## [2.2.2] - 2026-12-28

OpenAI shuts down `gpt-4o`, `gpt-4o-mini`, `gpt-4.1` and `gpt-4.1-mini` on January 14, 2027. If your `skill-bench.json` names one of them, change `config.model` to `gpt-6-luna`: upgrading does not change your file.

### Security
- The command settings in `skill-bench.json` are type-checked. Before, `"allow_host_execution": "false"` (with quotes) let allowed commands run on your machine when Docker was not active, and `allowed_commands` written as a string also accepted any command whose name was part of it. Only the boolean `true` now allows host execution, and a command setting with a wrong type refuses every command, with a warning. `validate` reports it. (GHSA-px3x-pp89-vrc9)
- A syntax error in `skill-bench.json` no longer prints the parser's message, which could include part of an API key stored there. Every command names the file instead, with the line and column when the JSON parser reports them. (#199)

### Added
- `run`, `compare`, `eval generate` and `validate` warn on stderr when the OpenAI model is one that shuts down on January 14, 2027. Reports on stdout and exit codes stay the same. (#236)

### Fixed
- Links in the installed gem point to packaged docs or the source repository, and package verification rejects missing relative link targets. Gem metadata links to the documentation, changelog and issue tracker. (#231)
- A tool result with bytes that are not UTF-8, such as from a binary file, no longer fails the eval. Those bytes are replaced before the result is sent, cached or reported. (#203)
- Tool arguments that are not a JSON object with the required string values now return an error to the model. Before, `write_file` could create a file named `path`, or write an empty file when `content` was missing. (#205)
- Config, skill and eval files are read as UTF-8 whatever the locale, so a non-ASCII character no longer fails a run under `LANG=C`. A file that is not valid UTF-8 now stops the run and is named. (#204)

### Changed
- `gpt-6-luna`, the default OpenAI model since 2.2.1, has now run an eval against the live API, with tool calls and both judge requests. (#200)
- The gem accepts `json` 2.21.2 or newer as well as 3.x, so it installs next to tools that need `json` below 3. (#202)
- Without a `version` input, the GitHub Action installs the newest 2.x from 2.2 on instead of the latest gem, and the CI examples pin the same, so 3.0 does not reach them. Action tags up to v2.2.1 still install the latest gem. (#201)
- If you change the model, for example from `gpt-4o` before it shuts down on January 14, 2027, move `.skill-bench-trends.json` aside first. The history records no model, so the next trend would compare two models. (#200)

## [2.2.1] - 2026-12-22

OpenAI shuts down `gpt-4o`, the old default OpenAI model, on January 14, 2027. If your `skill-bench.json` names `gpt-4o`, change `config.model`: upgrading does not change your file.

### Security
- `init`, `skill new`, `eval new` and `eval generate` no longer write through a symlink that leads out of the project. A project whose `skills/` or `evals/` links to a directory outside it is now refused.
- With an API key, an Ollama address from `providers.ollama` or `OLLAMA_BASE_URL` follows the same rule as any other: `http` to another machine needs `allow_insecure_base_url`. (#153)

### Added
- The GitHub Action has an optional `version` input that installs that gem version. Without it, the latest version is installed as before. (#179)
- A warning on stderr names the `skill_bundle_xml` files that were left out of the prompt, and why. (#175)

### Changed
- The default OpenAI model is `gpt-6-luna`. It was chosen from OpenAI's documentation and has not been tested against the live API. If it fails, set `config.model` to `gpt-4o`, which works until January 14, 2027. Scores are not comparable with `gpt-4o` runs. (#186)
- Agent requests to `gpt-6-luna` and `gpt-6-sol` turn reasoning off, which these models need to accept tools. (#186)
- Default models that providers have shut down are replaced for Gemini, Groq, DeepSeek and OpenRouter. A `skill-bench.json` from an older version still names the old model, so change `config.model` there. (#173)
- `init --gemini` writes the location `global`, which the new default model needs. Change `config.location` too if you switch an older file to the new model. (#173)
- Reported tokens and cost include the judge requests on every run, so they are higher than in 2.2.0 for the same eval. (#169)
- `skill new` and `eval new` no longer overwrite existing files unless you add `--force`. `eval generate` refuses an existing eval before the paid request unless you add `--force`. (#156, #157)
- A `SKILL_BENCH_` variable wins everywhere over the same name without the prefix, and `SKILL_BENCH_AZURE_OPENAI_*` and `SKILL_BENCH_BEDROCK_REGION` win over the config file. (#154)
- `validate` fails on criteria that `run` refuses, such as a missing core dimension, and on an invalid `follow_ups.json` or `metadata.json` next to the criteria file. (#161)

### Fixed
- The human report prints the `TREND` line and judge variance: the formatter read the trend from the top level instead of `response`. (#160)
- Sandbox and Docker failures keep their original error message instead of raising a `TypeError` while the error result is built, and JUnit failures include the error message. (#158)
- A finished evaluation is no longer reported as FAILED when `.skill-bench-trends.json` cannot be written. The scored report has no trend, and the error goes to stderr. (#168)
- The judge is asked once more when its reply is not valid JSON or has missing or invalid scores, so one bad reply no longer loses the whole evaluation. (#169)
- Totals and deltas are rounded to six decimals, so a gain of exactly `minimum_delta` passes, and reports no longer show values such as 9.999999999999996. (#170)
- Failed runs report the tokens and cost used so far, and keep the eval name as typed. (#171)
- `run --all` reports an eval that cannot be run as failed, with the reason, and still runs the others. The batch JSON lists the reasons under `errors`. (#161)
- The automatic Docker build prints to stderr, so it no longer corrupts JSON or JUnit output, and the image is built once when both agents start together. (#159)
- Groq requests go to `/openai/v1/chat/completions` by default, so the `request_path` workaround is no longer needed. A `base_url` on another host keeps `/chat/completions`. (#152)
- Ollama runs without an API key, and `config.base_url`, which was ignored before, is used after the environment variables. (#153)
- Runs, the judge and `validate` read the same variables, including `AZURE_OPENAI_*`, `AWS_BEARER_TOKEN_BEDROCK` and `AWS_REGION` when the config file does not set the value. A Bedrock config without a `location` follows an exported `AWS_REGION`. (#154)
- Current OpenAI and Anthropic models have a price, and `gpt-4o` uses its current price of $2.50/$10 per million tokens. `gpt-4.1` and `gpt-4.5` no longer get the `gpt-4` price. No cost is shown for a variant without a known price, such as `gpt-5.1-codex-mini`. (#172)
- `--cache` no longer stores failed responses, so the next identical request is tried again. (#174)
- `run --pack` and `compare` with `pack:` variants find skills in packs that list them in `directory.json` instead of `tile.json`. (#185)
- `compare` accepts `pack:` variants without listing the pack in `skill_sources`. (#162)
- `run --pack` without `--skill` stops before any run and says that a skill name is required. (#178)
- `skill new` writes a `SKILL.md` in every mode, and valid Ruby for hyphenated names. (#156)
- `eval generate` writes nothing when the reply has no task or its criteria are invalid, and it no longer deletes the directory. (#157)
- `skill-bench help` lists `compare --cache` and names only the runtimes that `eval new` accepts, `ruby` and `rails`. (#178)

## [2.2.0] - 2026-12-22

Baseline and context scores, deltas and trends are not comparable with earlier versions, because both agents now start from the same instructions.

### Security
- The judge uses the same `base_url` and other URL settings under `config` as the agents. It ignored them, and sent its requests to the provider's public host.
- The sandbox and the trend history handle files from untrusted evals, agents and repositories more safely. Upgrading is recommended.

### Added
- `skill-bench run --runs N` repeats an eval and reports the mean, minimum and maximum of the baseline, context and delta. The verdict uses the means, tokens and cost cover all runs, and a failed run is listed without discarding the others. The repeats bypass the response cache. (#133)
- Optional `follow_ups.json` next to `task.md` sends more user messages, one after each agent reply. The judge sees the whole conversation. (#135)
- `minimum_delta` accepts a negative integer such as `-10`, for evals where a skill should stay out of the way. (#132)
- The judge gets separate sections for the final message, the diff, files written under `.git/` and an ordered tool log. Text added by the harness is labelled. (#134)
- Claude Opus 5.6 is priced at $4/$20 per million tokens, and Claude Sonnet 5.6 at $2/$10.

### Changed
- The judge no longer reads `base_url`, `endpoint`, `api_version`, `location` or `project_id` from `providers.<name>`. Put them under `config`. Ollama's `base_url` is still read there.
- The diff the judge reads compares the final files with the source, so work that an agent commits now appears in it. Gitignored files do not.
- `Execution::Sandbox.capture_diff(path)` is now the instance method `#capture_diff`. `Sandbox.git_command` and `GIT_HARDENING` moved to `Execution::SandboxRepository`.
- A symlinked `.skill-bench-trends.json` counts as an empty history and is replaced by a regular file.
- The git commands SkillBench runs in a sandbox ignore your personal and system git configuration, including your ignore file.
- Baseline and context agents get the same base instructions, so the delta measures only the skill. The shared text no longer assumes Rails or that code must change. In `skill_bundle_xml` mode, an eval's `source/` files go to both agents. (#129)
- `PromptBuilderService.build_context` requires the baseline prompt as its fourth argument. (#129)
- A missing or invalid `skill-bench.json`, or one without a `provider`, is now an error. It used to give mock scores with only a warning, which could pass in CI. Use `skill-bench init --mock` to work offline. (#150)
- Default Anthropic model is `claude-sonnet-5-6`. Its default effort is `medium` (`high` on `claude-sonnet-5-5`), so scores may not compare with earlier runs. Set `config.model` to keep the old model.
- The judge prompt asks for the JSON object only, with no `<<...>>` markers. An "Invalid JSON" error now shows how the judge's reply ended.

### Fixed
- SkillBench no longer writes to another repository when `GIT_DIR` or a similar variable is set, as in some git hooks.
- A diff with text that is not valid UTF-8 no longer fails the run.
- A damaged trend history no longer replaces a good backup.
- A run that reaches `max_iterations` is scored on its diff and last message instead of failing. Every output format flags it as cut off, and it stays out of the trend history. (#127)
- The agent sandbox no longer contains the eval's own `criteria.json`, `metadata.json` or `follow_ups.json`, so the agent cannot read the rubric. (#128)
- The provider's default model is sent to the agent and the judge when none is configured. The home config's `config.model` is used before that default. (#130)
- `--format json` includes the verdict, totals, delta, thresholds, and each dimension's scores and reasoning. (#131)
- `compare` exits 0 when both variants pass. It always exited 1. It also prints why a variant failed. (#151)
- A judge reply that closes its JSON with a marker such as `<<END_JSON>>` is scored. It failed the whole eval with "Invalid JSON". Other text after the JSON still fails. (#126)
- `Registry::PackResolver` follows a deprecated skill to `new_name` when the entry sets one, instead of looking up the old name in the `moved_to` pack. A rename inside the same pack (`moved_to` is the pack's own source) now resolves; it returned nil before because the pack was marked visited.
- `scripts/ecosystem_audit.rb` treats `"moved_to": null` as removed with no replacement and passes it. A `deprecated_skills` entry with no `moved_to` key still fails.

## [2.1.1] - 2026-12-20

### Changed
- Every provider now retries HTTP 500, 502 and 504 and failed connections, as it already did 429, 503 and 529. A read timeout is retried once. A numeric `Retry-After` header sets the wait, up to 30 seconds.

### Fixed
- Claude Opus 4.5 is costed at $5/$25 per million tokens, not the Opus 4 price of $15/$75.
- An Anthropic reply with several text blocks keeps all of them. Only the first was read, so a reply whose first block was empty counted as empty.

## [2.1.0] - 2026-12-20

### Added
- `Clients::ResponseParser.parse_final_json` parses the JSON object that ends a model reply.

### Changed
- Default Anthropic model is `claude-sonnet-5-5`; `claude-sonnet-4-20250514` is retired.
- Anthropic `max_tokens` is 16000, up from 4096.
- A run where the model edits files but ends with an empty reply now fails. It used to count as a success.

### Fixed
- Anthropic thinking blocks are sent back unchanged, and parallel tool results share one user turn.
- Cut-off, refused and empty replies fail the run instead of counting as success.
- The judge accepts a reply that explains its scores before the JSON.
- `skill-bench eval generate` accepts a reply with fenced JSON or text before the JSON.
- HTTP 429, 503 and 529 responses are retried.
- Claude Opus 4.6 to 4.8 are no longer costed at Opus 4 prices; Claude Opus 5.5 is priced.

## [2.0.0] - 2026-09-24

### Changed
- Require Ruby 3.3 or newer. Ruby 3.1 and 3.2 are no longer supported.
- Update the runtime JSON and Parallel dependency major versions and refresh the development and test dependencies.

### Fixed
- Keep JSON report output pretty-printed with JSON 3.

## [1.4.0] - 2026-09-13

### Changed
- `Evaluation::Runner` no longer forwards `skill_context` to either judge. Callers still pass the argument; both prompts get `skill_context: nil`. See `docs/blind-comparisons.md`.

### Added
- Fixture-backed `evals/skills/create-service-object/basic`: fat `OrdersController`, passing starting tests, and a condensed `skills/create-service-object/SKILL.md`.
- Fixture-backed `evals/skills/write-yard-docs/basic`: undocumented `PriceCalculator`, passing starting tests, and a condensed `skills/write-yard-docs/SKILL.md`.
- Fixture-backed `evals/skills/triage-bug/basic`: buggy `Discount.apply` (integer division), passing happy-path tests, and a condensed `skills/triage-bug/SKILL.md`.
- Fixture-backed `evals/skills/refactor-process/basic`: duplicated `OrderProcessor` methods, passing characterization tests, and a condensed `skills/refactor-process/SKILL.md`.
- xAI (Grok) provider: OpenAI-compatible client at `https://api.x.ai/v1/chat/completions`, default model `grok-4`, `skill-bench init --xai`, env `SKILL_BENCH_XAI_API_KEY` or `XAI_API_KEY`.
- Amazon Bedrock provider: Runtime OpenAI-compatible Chat Completions with a Bedrock API key (`AWS_BEARER_TOKEN_BEDROCK` or `SKILL_BENCH_BEDROCK_API_KEY`), default region `us-east-1`, default model `amazon.nova-lite-v1:0`. IAM SigV4 is not included.
- Judge golden trace fixture (`test/fixtures/judge_traces/canonical.json`) and `Judge::Variance` (sample mean/stddev/spread over repeated totals). Verdict math unchanged.
- Record inter-run judge totals from `.skill-bench-trends.json`: trend output includes `JUDGE n/mean/σ/spread` when the same eval+skill has two or more context totals.

### Documentation
- Align user docs with shipped 1.3.1: OpenRouter and mock in the provider list, Azure env var `SKILL_BENCH_AZURE_OPENAI_API_KEY`, Mistral key via `skill-bench.json` (no env mapping).
- Document `--cache` and `--mock` in `skill-bench --help`.
- Refresh `docs/architecture.md` to the live CLI → RunnerService → sandbox/Docker → blind judge path.
- Add `ROADMAP.md`; mark `plans/` as historical.
- Expand `AGENTS.md` with docs pointers, TDD, and service-object conventions.

## [1.3.1] - 2026-08-11

### Fixed
- Restore `Sandbox#setup_git` after a broken rename left a `NameError` on `subcommands` and incorrectly prefixed git args (broke sandbox init and live Docker CI).
- Convert config memoization tests to Mocha so they no longer depend on minitest `Object#stub` / `minitest-mock`.

### Security
- Require `json` `>= 2.21.2` (CVE-2026-71847). Constraint is `~> 2.21, >= 2.21.2`.

### Changed
- Reek policy: high-signal detectors only for CI; documented triage in `.reek.yml`.
- Test helper strips provider `MODEL` / `BASE_URL` / related env vars (not only API keys) for hermetic runs.

## [1.3.0] - 2026-08-08

### Security
- Ship Docker container isolation for `run_command` when a Docker daemon is available: packaged `evaluator-sandbox` image, skip-rebuild when the versioned tag exists, hardened `docker run` flags (`--network none`, non-root, cap-drop). Host execution remains fail-closed via `allow_host_execution` (default `false`) when no container is active (#86–#91).
- `ProviderConfig#fetch_config` honors explicit `nil` option values so a missing API key is not replaced by a global/home config key (fixes flaky/wrong credential resolution in validate and clients).

### Added
- `docs/docker.md` image contract and `rake docker:build` (tags `evaluator-sandbox:<VERSION>` and `:latest`).
- Opt-in live Docker integration tests (`SKILL_BENCH_DOCKER_TESTS=1`) and CI `container-integration` job.

## [1.2.0] - 2026-07-01


### Added
- `skill-bench validate` (alias `doctor`): a pre-flight check that validates `criteria.json` via `CriteriaValidator`, schema-checks `skill-bench.json`, and reports missing provider API keys — all without running an eval or hitting the network (#45).
- `--format html`: a self-contained HTML report rendering the delta-score table and the baseline/context iteration timelines, with all dynamic text escaped (#44).
- Per-run token & cost accounting: agent token usage is threaded through the run, an estimated USD cost is shown in the human report (`Tokens: N | Est. Cost: $X.XXXX`) and exposed in JSON output; new `Services::CostCalculator` with a per-model price table (#40).
- Opt-in content-addressed response caching via `--cache` / `SKILL_BENCH_CACHE`: identical agent/judge calls — notably `compare`'s twice-run skill-less baseline — reuse a cached response instead of hitting the network. Default off (#42).
- Batch CI surfaces: a `--summary` JSON gate (aggregate pass/fail counts, summed tokens/cost, worst-delta eval) and per-eval `<testcase>` aggregation in JUnit output, plus a top-level composite `action.yml` so downstream repos can gate skill changes with `uses: igmarin/ruby-skill-bench@v1` (#46).
- Mistral provider, an OpenAI-compatible client subclass (#47).
- `skill-bench init --mock` scaffolds a ready-to-run offline `mock` config (`{"provider":"mock","max_execution_time":30}`) (#53).
- Community-health files: `CODE_OF_CONDUCT.md` (Contributor Covenant 2.1), issue templates, and a pull-request template (#38).
- Runnable, fully offline `examples/offline-quickstart/` that demonstrates a complete eval with the built-in `mock` provider — no API keys, no network (#49).
- Example files are now tracked: removed the blanket `examples/` rule from `.gitignore` (#48).

### Security
- Documented that the command allowlist authorizes only the base token, so any allowlisted wrapper binary (`rake`, `rspec`, `make`, `find`, `git`) is equivalent to arbitrary host execution, and tied this to the fail-closed host-execution model. Added an optional, default-off `command_argument_constraints` hook to constrain high-risk allowed commands (#21).

### Performance
- Provider resolution now parses `skill-bench.json` at most once per run via an mtime-memoized load, removing a redundant per-run file read + parse (#31).
- Baseline and context agent runs now execute concurrently, roughly halving the dominant agent phase of a run. The previously unused `parallel` dependency is now wired into the active `RunnerService` path (#26).

### Fixed
- An explicit `{"provider":"mock"}` config no longer prints a misleading "Config load failed" warning on a clean offline run; genuine load failures (missing/broken config) still warn (#54).
- `Judge::Prompt` no longer emits an empty `## Skill Context` section on baseline (skill-less) runs. The empty header had caused the `mock` provider to score baseline and context identically (delta 0); baseline prompts are now cleaner and offline scoring is correct (#58).

### Documentation
- `docs/architecture.md` now shows the correct `.skill-bench-trends.json` filename and notes the `.skill-bench-trends.json.bak` auto-backup (#39).
- Corrected the evaluation-history filename throughout the README and docs: the engine writes `.skill-bench-trends.json`, not the previously-documented `.skill-bench-history.json` (#34).

## [1.1.0] - 2026-06-23

### Added
- `CONTRIBUTING.md` with development setup, code-style, service-object, TDD, and security-reporting guidance.
- README "Security" / "Threat Model" section documenting the sandbox, command controls, and resource limits.
- `Clients::ResponseBuilder` service object for standardized success/error response hashes.
- `Clients::RetryHandler` for retrying transient provider HTTP failures.
- Command-safety constants including the `DANGEROUS_COMMANDS` blocklist.

### Security
- Hardened command execution in `tools/run_command.rb` (allowlist + dangerous-command blocklist, tokenized execution).
- Strengthened sandbox path/symlink validation in `execution/sandbox.rb`.
- Added file-size and symlink restrictions to context hydration in `execution/context_hydrator.rb`.

### Changed
- Refactored the HTTP client layer (`clients/base_client.rb`, `clients/request_builder.rb`, `clients/response_error_handler.rb`) around the new `ResponseBuilder` / `RetryHandler`.

## [1.0.0] - 2026-05-28

### Added
- `Mock` client provider for structured scoring simulations without hitting LLM API.
- `ecosystem-audit.rb` script for validating consistency across all sibling repositories in the ecosystem.
- `Config::Store#skill_sources` — multi-repo skill source mapping parsed from `skill-bench.json` (Phase 5)
- `SourcePathResolver` skill source fallback — when a skill is not found locally, iterates `skill_sources` config entries and returns first match
- `Registry::PackResolver` — resolves skill paths from ecosystem registry manifest (`registry.json` → `tile.json` → skill path)
- `--pack` flag on `skill-bench run` — resolve skills via registry manifest with configurable `--registry-manifest` path
- `skill-bench compare` command — run the same eval with two skill variants and print side-by-side comparison report
- 10 extracted atomic skill eval stubs: `write-yard-docs`, `create-service-object`, `define-domain-language`, `model-domain`, `triage-bug`, `integrate-api-client`, `implement-calculator-pattern`, `review-domain-boundaries`, `respond-to-review`, `skill-router`
- `ReactAgent::Step.call` now returns `:iteration` metadata (`:thought`, `:tools_used`, `:observation_summary`) for per-step timeline rendering
- `ReactAgent::LoopRunner` collects `:iterations` array into the final response
- `DeltaReport` now preserves full per-dimension judge reasoning via `baseline_dimensions` and `context_dimensions` attributes
- `RunnerService` captures `baseline_iterations` and `context_iterations` from sandboxed `ReactAgent` runs
- `OutputFormatter` human output now renders iteration timelines (`=== BASELINE ITERATIONS ===`, `=== CONTEXT ITERATIONS ===`)
- `OutputFormatter` human output now renders actionable feedback sections (`=== WHAT WENT WELL ===`, `=== WHAT WENT WRONG ===`, `=== ADVICE ===`) using an 80% score threshold
- `FormattingHelpers` shared module — `humanize`, `delta_str`, `truncate`, `trend_icon`
- `IterationFormatter` service — formats ReAct loop step timelines
- `DeltaTableFormatter` service — formats dimension scoring table, totals, trend, and verdict
- `FeedbackGenerator` service — categorizes dimension scores into well/wrong/advice from judge reasoning
- `JsonFormatter` service — extracted JSON formatting from `OutputFormatter`
- `JUnitFormatter` service — extracted JUnit XML formatting from `OutputFormatter`
- `max_iterations` default bumped from 10 to 25 (configurable via `skill-bench.json`)
- `TemplateRegistry` service for programmatic eval scaffolding with 10 Rails pattern categories (`crud`, `api`, `background_job`, `controller`, `model`, `migration`, `concern`, `policy`, `form_object`, `view_component`)
- `TemplateRegistry` supports three template types: `task_md`, `criteria_json`, `skill_md`
- `TemplateRegistry` variable interpolation using `{{variable_name}}` syntax
- `Eval` model now loads and exposes metadata from `metadata.json`
- `RunnerService` context-aware system prompts with `skill_bundle_xml` context mode
- `RunnerService` source path resolution via `SourcePathResolver` for context hydration
- `ProviderSchemas` registry for provider configuration templates (8 providers: OpenAI, Anthropic, Gemini, Azure, Ollama, Groq, DeepSeek, OpenCode)
- `SkillResolver` service for resolving skills by path or name with recursive discovery
- `Cli::InitCommand`, `Cli::RunCommand`, `Cli::SkillCommand`, `Cli::EvalCommand` — extracted CLI subcommand handlers
- `Cli::HelpPrinter`, `Cli::ResultPrinter` — extracted CLI output formatters
- `Config#to_provider` method for building Provider model from config
- `ResponseParser` now handles Array response bodies gracefully
- `SkillBench::HelpRequested` — shared sentinel exception for CLI help handlers
- `Sandbox#copy_source_files` — explicit file copy with symlink validation and dotfile support
- `Sandbox#docker_available?` — checks for Docker before attempting container start
- Top-level exception handler in `bin/skill-bench` for graceful error reporting
- `Judge#build_prompt` — extracted prompt builder with UUID-based delimiters to prevent prompt injection
- `Judge#escape_prompt_content` — escapes XML-like tags in user content before interpolation
- `EvalNew::ALLOWED_RUNTIMES` constant (`%w[ruby rails]`) with runtime validation guard
- `SkillResolver` sibling-directory prefix bypass test coverage

### Changed
- `Registry::PackResolver` recursively resolves deprecated skill redirects, traverses `depends_on` pack chains, and strips `/SKILL.md` suffix from path names.
- `SkillResolver` allows sibling paths inside `skill_sources` to bypass boundary checks.
- **BREAKING:** `skill-bench init` now requires a provider flag (`--openai`, `--gemini`, etc.)
- **BREAKING:** Config format changed from multi-provider to single-provider: `{ "provider": "...", "max_execution_time": N, "config": {...} }`
- **BREAKING:** `skill-bench run` no longer accepts `--provider` flag — reads provider from config
- `Skill.discover` now searches recursively for nested skill directories
- `Config` model switched from YAML (`.agent-eval.yml`) to JSON (`skill-bench.json`)
- `RunnerService` reads provider from config file instead of accepting `provider_name` parameter
- CLI refactored from monolithic class (~230 lines) to thin dispatcher (~45 lines) with extracted command modules
- `print_result` checks `result[:pass]` instead of `result[:success]` for correct scoring output
- **BREAKING:** Environment variable prefix changed from `AGENT_EVAL_` to `SKILL_BENCH_`
- `RunnerService` status values normalized from strings to symbols (`:success`, `:error`, `:passed`)
- `ScoringService#error_score` fixed: `.round` was called on Array instead of Numeric
- `ResultPrinter` now delegates to `OutputFormatter` for consistent human-readable output
- `OutputFormatter` refactored from 332-line monolith into thin dispatcher (125 lines) + 6 focused services under `SkillBench::Services`
- `ToolExecutor` suppresses `=== Calling Tool: ===` debug output during test runs (`defined?(Minitest)` guard)
- `ErrorLogger` now suppresses stderr output during test runs unless the test explicitly captures `$stderr` via `StringIO`
- `ReactAgent::LoopRunner#attach_step_number` and `#merge_iterations` now have YARD documentation
- `ReactAgent::Step` extracted local variables (`tool_calls_array`, `thought`) to eliminate duplicate method calls
- `Provider::ALLOWED_PROVIDERS` now derived from `ProviderSchemas.names` (single source of truth)
- `Config.store#assign_current_llm_provider` simplified from obfuscated array/grep pattern to simple conditional
- `ResponseErrorHandler.log_error` now delegates to `ErrorLogger` (DRY)
- `Sandbox` only starts Docker container when `docker` is available and Dockerfile exists
- `RunnerService` duplicated `provider.merged_config` rescue blocks extracted to `safe_merged_config` helper

### Fixed
- Added `Config.reset` call in CLI boot to initialize config, with test-suite override protection to avoid workspace test pollution.
- `CLI` HelpPrinter constant fully qualified to prevent NameError
- All CLI command help handlers return `0` instead of calling `exit` (composable/testable)
- `InitCommandTest` verifies no config file created on missing provider
- `InitCommandTest` verifies existing config preserved when `--force` not used
- `RunCommandTest` has explicit `require 'json'`
- `RunnerServiceTest` extracted `write_mock_config` helper to eliminate duplication
- `ResponseParser.parse_body` no longer crashes on Array response bodies
- `RunnerService.resolve_provider` builds proper `Models::Provider` instead of raw Hash
- `ProviderRegistry.for` now receives symbol keys for correct provider lookup
- `print_result` now displays actual error messages instead of "Unknown error"
- Reek: `NestedIterators` in `handle_init` extracted to `register_provider_options`
- Reek: `FeatureEnvy` in `RunnerService#resolve_provider` moved to `Config#to_provider`
- Reek: `DuplicateMethodCall` in `print_result` eliminated with local variables
- `Config#to_provider` now returns nil when provider_name is nil (prevents malformed Provider)
- `RunnerService` memoizes `resolve_provider` to avoid double Config.load calls
- `RunnerService.mock_provider` extracted to module-level `MOCK_PROVIDER` constant Struct
- `SkillResolver.resolve_by_name` now detects and raises on duplicate skill names
- `ProviderSchemas.for` returns a dup of the schema to prevent registry mutation
- `ProviderSchemas::PROVIDER_SCHEMAS` inner hashes are now frozen (deep freeze)
- `Cli::InitCommand` error message now dynamically lists available providers
- Removed stale `require 'yaml'` from `Config` model
- Test teardown in `InitTest` and `InitProviderTest` now restores original working directory
- `SkillTest` no longer uses global `Dir.chdir` — uses absolute temp paths instead
- Added missing `require 'json'` to `RunnerServiceTest`
- `OutputFormatter` no longer double-escapes `score` in JUnit XML failure messages
- `InitCommand` and `RunCommand` `return 0` inside OptionParser blocks replaced with `raise HelpRequested` (prevents LocalJumpError)
- `RunCommand` validates `--skill` is present before invoking `Commands::Run`
- `OutputFormatter#format_delta_report` cyclomatic/perceived complexity reduced from 12 to ≤10 by extracting `build_iteration_lines`
- `FeedbackGenerator#generate_feedback` ABC size reduced from 59 to ≤50 by extracting `categorize_dimensions`, `extract_values`, `compute_percentage`, `build_categorization`, `assemble_feedback_lines`, and `append_section`
- `ContextHydrator` escapes file content with `CGI.escapeHTML` before XML insertion
- `Sandbox.capture_diff` uses separator-aware path validation (`tmp_prefix + File::SEPARATOR`)
- `RunnerService` silent config errors now propagate clear error messages instead of falling back to mock provider
- `HelpPrinter` now documents `--format`, `eval generate`, and multi-skill chaining
- `EvalNew` default runtime changed from `'generic'` to `'ruby'`
- `OutputFormatter#format_junit` now reads from `result[:response][:report].verdict` (DeltaReport format) with legacy fallback
- `test_helper.rb` glob require replaced with canonical `require_relative '../lib/skill_bench'`
- `SimpleCov.start 'rails'` changed to `SimpleCov.start` (non-Rails gem)
- `OpenRouterTest` `$stderr` reassignment wrapped in `begin...ensure` to prevent leakage
- `ContextHydratorTest` hardcoded temp filename replaced with unique suffix (`Process.pid + Time.now.to_f`)
- `OpenCode` provider docs now reference correct `SKILL_BENCH_OPENCODE_BASE_URL` env var
- `README` config precedence wording aligned with hierarchy section
- `README` "Step 2" heading clarified: "Run the Eval (Baseline + Context)"
- `SourcePathResolver` caches `extract_skill_name` result to avoid redundant method calls
- `PackResolver` adds nil guard for source before string split to prevent NoMethodError
- `PackResolver` validates resolved skill paths are inside source directory to prevent directory traversal
- `AgentSpawnerService` wraps sandbox execution in rescue block to catch exceptions and return standardized error shape
- `AgentSpawnerService` extracts `run_agent` method to reduce cyclomatic complexity from 11 to 5
- `ComparisonReporter` matches dimensions by name instead of index for robust comparison
- `ComparisonReporter` uses `to_h` instead of `map{}.to_h` for dimension lookup
- `ExitCodeCalculator` handles both Hash and object report types for verdict extraction
- `JudgeParamsBuilder` catches specific exceptions (KeyError, NoMethodError) and removes useless rescue
- `ProviderResolver` catches config loading errors (JSON::ParserError, ArgumentError, Errno::ENOENT) with fallback to mock
- `VariantResolver` adds require for `ManifestFinder` to fix load order
- `VariantResolver` raises ArgumentError on unknown variant types instead of returning nil
- `ProviderResolverTest` resets Config state in teardown to prevent test leakage
- `CompareCommandTest` wraps stdout capture in begin/ensure for exception safety
- `CompareCommandTest` removes duplicate variant parser tests (already in variant_parser_test.rb)
- `RunnerServiceTest` updated to expect mock provider fallback instead of raising on missing config

### Security
- **CRITICAL:** `allowed_commands` nil default no longer allows unrestricted command execution — now returns clear error
- Sandbox copies dotfiles (hidden files) instead of skipping them via `Dir.glob('*')`
- Sandbox validates symlinks don't escape source directory before copying
- `allowed_commands` error message no longer discloses the full allowlist to the agent
- Judge prompt uses UUID-based delimiters to prevent XML tag breakout injection
- Judge escapes `</` sequences in user-provided content before interpolation
- Docker sandbox gracefully skips when Dockerfile is missing (prevents host execution without isolation)
- `Provider.merged_config` error message no longer discloses exact ENV variable name
- `Migration::ProviderMigrator` disables YAML aliases (`aliases: false`) to prevent amplification attacks
- `EvaluateCommand#safe_expand_path` now resolves symlinks with `File.realpath` before boundary validation; rejects `ENOENT`/`EACCES`
- `SkillResolver#resolve_by_path` uses path-separator-aware prefix match (`cwd + File::SEPARATOR`) to prevent sibling-directory bypass
- `ContextHydrator#collect_context_files` explicitly rejects `File.symlink?(f)` before inclusion
- `OutputFormatter#format_junit` now defensively XML-escapes `score` in failure message attributes
- `ResponseParser#strip_markdown_fences` guards against `nil`/`non-String` input
- `BaseClient` now explicitly requires `retry_handler` (removes load-order dependency)
- Legacy evaluation pipeline (`EvaluateCommand`, `Runner`, `TaskEvaluator`, and associated services) marked `@deprecated` and removed from `skill_bench.rb` require chain

### Removed
- `ScoringService` dead code: `DEFAULT_FAIL_THRESHOLD` and `fail_threshold` (never used in scoring logic)
- `Config.load` redundant `recursive_symbolize_keys` (JSON.parse already symbolizes keys)
- `RunnerService` useless `@resolve_provider ||=` memo (instances are single-use)
- `Provider` ActiveSupport dependency for `deep_symbolize_keys` (replaced with manual symbolization)
- `lib/skill_bench/mcp/` directory — MCP server stub (never required, dead code)

### Quality
- 631 tests, 0 failures
- 91.82% line coverage
- Rubocop: 0 offenses
- Reek: 0 warnings

## [0.1.0] - 2026-05-07

### Added
- Deterministic scoring engine (`ScoringService`) with composite scoring: test pass rate (50%), timing compliance (30%), error handling (20%)
- Hierarchical configuration loading: code defaults → home JSON → local JSON → environment variables
- `criteria.json` integration with configurable pass/fail thresholds
- 7 LLM providers: OpenAI, Anthropic, Gemini, Azure OpenAI, Ollama, Groq, DeepSeek
- OpenCode provider support
- 4 core CLI commands: `init`, `run`, `skill new`, `eval new`
- Rails skill templates: service object, concern, ActiveRecord model
- Git sandbox isolation for all evaluation runs
- ReAct loop with tool execution (run_command, read_file, write_file)
- LLM-powered judge for code diff evaluation
- JUnit XML output for CI/CD integration
- Benchmark history persistence with atomic writes

### Changed
- Renamed from `agent-eval` to `ruby-skill-bench`
- Merged `Evaluator::` and `AgentEval::` namespaces into `SkillBench::`
- Renamed CLI executable from `evaluate` to `skill-bench`
- Config file format from `.agent-eval.yml` to `.skill-bench.json`
- Increased LLM request timeout from 10s to 120s (configurable)
- Replaced `puts` with `warn` for debug output in ReAct loop

### Security
- `ContextHydrator` now escapes file paths with `CGI.escapeHTML` to prevent XML injection
- `Sandbox.capture_diff` validates sandbox directory is within temp directory to prevent path traversal
- `Provider.merged_config` validates provider name against allowlist before env var interpolation
- `Sandbox` now explicitly requires `open3` (was implicitly loaded)
- `ReactAgent::Step` duplicates messages array to prevent caller mutation
- `OutputFormatter.format_junit` escapes failure message content in XML attributes
- Path validation to prevent directory traversal in eval paths
- URL parameter sanitization with `CGI.escape` for all provider endpoints
- YAML Symbol DoS prevention (`permitted_classes: []`)
- Atomic file writes with `flock` to prevent race conditions
- `EVALUATOR_HISTORY_FILE` path validation against allowed prefixes

### Fixed
- `Config.reset` now applies full pipeline (defaults → JSON → ENV)
- Nil-safety across agent response handling
- Judge response key type mismatch (symbol vs string)
- `Dir.home` crash in container environments
- AgentRunner return type confusion in TaskEvaluator

### Quality
- 317 tests, 0 failures
- 89.9% line coverage
- Rubocop: 0 offenses
- Reek: 0 warnings
