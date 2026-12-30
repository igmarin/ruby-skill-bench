# Ruby Skill Bench

![Ruby Skill Bench Logo](https://github.com/user-attachments/assets/056d7ca4-8671-41ec-9efb-e323b73fb135)

[![CodeRabbit Reviews](https://img.shields.io/badge/CodeRabbit-Reviews-FF570A?labelColor=171717)](https://coderabbit.ai)
[![Ask DeepWiki](https://img.shields.io/badge/Ask-DeepWiki-0969DA)](https://deepwiki.com/igmarin/ruby-skill-bench)

Ruby Skill Bench tells you whether a skill (a `SKILL.md` file of instructions for an AI coding agent) improves the agent's work. It gives the agent the same task twice, once without the skill and once with it. A judge model then scores each result separately against criteria you write. The report shows both scores, the difference, and a PASS or FAIL. The tool is a Ruby gem, but the tasks and skills can be about any language.

## Terms

- **Skill**: a `SKILL.md` file of instructions for an AI coding agent, kept under `skills/<name>/`.
- **Eval**: a directory, normally `evals/<name>/`, holding the task both runs receive (`task.md`) and what the judge scores (`criteria.json`).
- **Baseline run**: the agent does the eval's task without the skill.
- **Context run**: the agent does the same task with the skill loaded.
- **Dimension**: one scored aspect of the result in `criteria.json`, with a `max_score` weight; the weights add up to 100.
- **Delta**: the context score minus the baseline score, per dimension and in total.
- **Verdict**: PASS when the context score reaches the pass threshold and the delta reaches the minimum delta, FAIL otherwise.
- **Pack**: a named set of skills found through the `agent-mcp-runtime` registry with `--pack`, instead of under `skills/`.

Two similar names are not the context run: the `context` field of `criteria.json` is one line telling the judge what the eval measures, and the `context_mode` setting in an eval's `metadata.json` controls which extra files are inlined into the prompts.

## Quickstart

Steps 1 to 4 are free, and once the gem is installed they work offline. Step 5 gives the first real result: it needs an API key and costs money.

### 1. Install

You need Ruby 3.3 or newer.

```bash
gem install ruby-skill-bench
```

With Bundler, add `gem 'ruby-skill-bench'` to your `Gemfile` and put `bundle exec` before each command below.

### 2. Create a project

This needs no API key and no network. Run it in an empty directory:

```bash
mkdir skill-bench-demo && cd skill-bench-demo
skill-bench init --mock
skill-bench skill new service-result
skill-bench eval new user-registration
```

You now have these files:

| File | Purpose |
|------|---------|
| `skill-bench.json` | Provider and settings |
| `skills/service-result/SKILL.md` | The skill under test |
| `evals/user-registration/task.md` | The prompt both runs receive |
| `evals/user-registration/criteria.json` | What the judge scores, and the pass limits |

`skill new` and `eval new` do not overwrite existing files unless you add `--force`.

### 3. Replace the placeholders

`skill new` and `eval new` write placeholder text, which is not worth scoring. The first eval guide has a [complete skill, task and criteria](docs/first-eval-guide.md#2-write-the-skill) for the files you just created. Paste the three blocks that start with `cat >` from its steps 2, 3 and 4 into your shell. Skip the `skill new` and `eval new` commands there, because you already ran them.

### 4. Check it offline

```bash
skill-bench validate --criteria evals/user-registration/criteria.json
skill-bench run user-registration --skill service-result
```

The report of the last command includes these lines. The judge's feedback follows them, and the command exits with code 1:

```text
  TOTAL                       80/100    80/100      +0

  VERDICT: FAIL (threshold: 70, minimum delta: 10)
```

That FAIL is expected. The mock provider gives both runs the same fixed score. It checks that your files load and shows you the report, but it does not measure a skill.

### 5. Run it with a real model

Switch the provider and set its key. This example uses OpenAI:

```bash
skill-bench init --openai --force
export SKILL_BENCH_OPENAI_API_KEY=your-api-key
skill-bench validate --criteria evals/user-registration/criteria.json
skill-bench run user-registration --skill service-result
```

Each run makes paid calls: two agent runs, each with several model calls, and two judge calls. A judge is asked once more if its reply cannot be read.

The supported providers are OpenAI, Anthropic, Gemini, Azure OpenAI, Ollama, Groq, DeepSeek, Mistral, OpenCode, OpenRouter, xAI and Amazon Bedrock. Some need more than a key. See [configuration](docs/configuration.md) for the variables and default models.

## Commands

| Command | What it does |
|---------|--------------|
| `skill-bench init --<provider>` | Write `skill-bench.json`. Add `--force` to replace it. |
| `skill-bench skill new <name>` | Create `skills/<name>/SKILL.md` |
| `skill-bench eval new <name>` | Create `evals/<name>/` with a task and criteria |
| `skill-bench eval generate <skill>` | Ask the model to write an eval from a skill (paid) |
| `skill-bench validate` | Check config, criteria and key without calling a model. `doctor` is an alias. |
| `skill-bench run <eval> --skill <name>` | Run one eval. Repeat `--skill` to combine skills. |
| `skill-bench run --all --skill <name>` | Run every eval under `evals/` |
| `skill-bench compare <skill> --variant-a A --variant-b B --eval PATH` | Compare two versions of a skill |
| `skill-bench help` | List every command and option |

Useful options for `run`:

| Option | Effect |
|--------|--------|
| `--runs N` | Repeat the eval and report mean, minimum and maximum (2.2.0 or newer) |
| `--format json` | Also `junit` or `html`. The default is `human`. |
| `--evals-dir DIR` | Run every eval under another directory |
| `--summary` | Print a JSON summary of a batch run |

`run` exits with 0 when every eval passes and 1 when one fails or an error stops the run. `compare` exits with 0 when both variants pass, and 1 otherwise.

The [testing guide](docs/testing-guide.md) covers the eval files, output formats, batch runs and `compare` in full.

## Read a verdict

This report was printed by the real formatter from example scores:

```text
  Provider: openai
  Tokens: 18432  |  Est. Cost: $0.0934

  DIMENSION                BASELINE   CONTEXT    DELTA
  ──────────────────────── ───────── ───────── ───────
  Correctness (30)                24        27      +3
  Skill Adherence (25)             6        23     +17
  Code Quality (20)               15        17      +2
  Test Coverage (15)               8        10      +2
  Documentation (10)               6         8      +2
  ──────────────────────── ───────── ───────── ───────
  TOTAL                       59/100    85/100     +26

  VERDICT: PASS (threshold: 70, minimum delta: 10)

  === WHAT WENT WRONG ===
  Test Coverage (10/15, baseline: 8/15)
    No test covers a password that is too short.
```

- **BASELINE** is the score without the skill. **CONTEXT** is the score with it. **DELTA** is the difference.
- **PASS** needs both: context at or above the threshold, and delta at or above the minimum delta.
- A **high score with a small delta** means the model did not need the skill for this task.
- A **negative delta** means the run with the skill scored lower.
- Check the **Provider** line first. `mock` means the scores are fixed and measure nothing.

## Getting useful results

1. Write a task the model gets wrong without the skill. If the baseline is already high, there is nothing to measure.
2. Give `skill_adherence` your own description that names something visible in the output. The judge never sees the skill, and the default description asks about patterns "defined in the skill", which it cannot check.
3. Run `validate --criteria evals/<name>/criteria.json` before you pay for a run.
4. Use `--runs 3` or more before you believe a small delta. One run cannot separate it from noise.
5. Change one thing in the skill, then run the same eval again.

[Recommended usage](docs/recommended-usage.md) explains each of these, and when the tool is not worth using.

## Documentation

| Page | Read it to |
|------|------------|
| [First eval guide](docs/first-eval-guide.md) | Go from nothing to a real result |
| [Recommended usage](docs/recommended-usage.md) | Design good evals, control cost, set up CI |
| [Testing guide](docs/testing-guide.md) | Look up eval files, output formats and batch options |
| [Configuration](docs/configuration.md) | Set up a provider, allowed commands and skill sources, or fix an error |
| [Comparing skill revisions](docs/blind-comparisons.md) | Compare two versions of a skill fairly |
| [Docker](docs/docker.md) | Understand the container that commands run in |
| [Architecture](docs/architecture.md) | Find your way around the code |
| [Examples](https://github.com/igmarin/ruby-skill-bench/blob/main/examples/README.md) | Run the offline eval, the Ruby API and the CI template |
| [Changelog](https://github.com/igmarin/ruby-skill-bench/blob/main/CHANGELOG.md) | See what changed in each version |

To use it in CI, see the [CI example](https://github.com/igmarin/ruby-skill-bench/blob/main/examples/ci/README.md).

## What a major version protects

This project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html). A change that breaks one of these needs a new major version:

- The commands and their options
- The [exit codes](docs/testing-guide.md#verdict-and-exit-codes)
- The keys of the [JSON output](docs/testing-guide.md#json) and of [`skill-bench.json`](docs/configuration.md#keys-in-skill-benchjson)
- The [eval file formats](docs/testing-guide.md#eval-files): `task.md` and `criteria.json`
- The environment variables documented in [configuration](docs/configuration.md)
- The inputs and outputs of the [GitHub Action](docs/testing-guide.md#ci-and-the-github-action)
- These Ruby constants, available after `require 'skill_bench'`:
  - `SkillBench::OutputFormatter`
  - `SkillBench::Services::RunnerService`
  - `SkillBench::Services::TemplateRegistry`
  - `SkillBench::Services::TemplateRegistry::CATEGORIES`

Everything else is internal and can change in any release, including every other Ruby class.

## Security in brief

- The agent works on a temporary copy of the eval directory. The scoring files are left out of that copy.
- The agent's command tool refuses every command that is not in `allowed_commands`. Leave that list out unless an eval needs it. Many tools can start other programs, so allowing one can be the same as giving the agent a shell.
- Allowed commands run in a Docker container without network access. If Docker is not available, they are refused unless you set `allow_host_execution`.
- The sandbox limits mistakes. It is not a security boundary, with or without Docker, so read a skill or eval you did not write before you run it.
- Keep API keys in environment variables and leave `api_key` as `null` in `skill-bench.json`.

See [SECURITY.md](https://github.com/igmarin/ruby-skill-bench/blob/main/SECURITY.md) for the threat model and for how to report a vulnerability privately.

## Files to ignore in Git

Each scored run adds an entry to `.skill-bench-trends.json` in the current directory, unless an agent was cut off at the step limit. With `--runs`, one cut-off repeat is enough to skip the entry. Add this line to your `.gitignore`, unless your team wants to share the history:

```text
.skill-bench-trends.json*
```

You can commit `skill-bench.json` as long as it contains no key.

## Related projects

| Repository | Role |
|------------|------|
| [ruby-core-skills](https://github.com/igmarin/ruby-core-skills) | Shared Ruby skills |
| [rails-agent-skills](https://github.com/igmarin/rails-agent-skills) | Rails skills and agents |
| [hanakai-yaku](https://github.com/igmarin/hanakai-yaku) | Hanami and dry-rb skills and agents |
| [agnostic-planning-skills](https://github.com/igmarin/agnostic-planning-skills) | Planning skills and agents |
| [agent-mcp-runtime](https://github.com/igmarin/agent-mcp-runtime) | Command-line runtime and skill pack registry |

The [ecosystem overview](https://github.com/igmarin/agent-mcp-runtime/blob/main/docs/ecosystem.md) shows how they fit together.

## Contributing and support

- [CONTRIBUTING.md](https://github.com/igmarin/ruby-skill-bench/blob/main/CONTRIBUTING.md) explains the development setup and checks.
- [ROADMAP.md](https://github.com/igmarin/ruby-skill-bench/blob/main/ROADMAP.md) lists planned work.
- [GitHub Issues](https://github.com/igmarin/ruby-skill-bench/issues) is the place for bugs and questions. Include your Ruby version, the output of `gem list ruby-skill-bench`, the command you ran and the error. Remove any API key first.

## License

Released under the [MIT License](LICENSE).
