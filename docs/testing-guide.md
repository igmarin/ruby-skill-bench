# Evals and output reference

How eval files work, what the judge sees, and what each output format contains.

- New here? Start with the [first eval guide](first-eval-guide.md).
- Advice on writing good evals and reading scores: [recommended usage](recommended-usage.md).
- Providers, keys, allowed commands, Docker: [configuration](configuration.md).

`follow_ups.json` and `--runs` need version 2.2.0 or newer.

## Contents

- [Eval files](#eval-files)
- [Should-not-trigger evals](#should-not-trigger-evals)
- [Running evals](#running-evals)
- [Verdict and exit codes](#verdict-and-exit-codes)
- [Output formats](#output-formats)
- [Trends file](#trends-file)
- [Generating evals from Ruby](#generating-evals-from-ruby)
- [CI and the GitHub Action](#ci-and-the-github-action)

## Eval files

An eval is a directory, normally `evals/<name>/`:

| File | Required | Purpose |
|------|----------|---------|
| `task.md` | Yes | The message both agents receive. |
| `criteria.json` | Write one always | What the judge scores. Without it the run continues, but the scores mean nothing. |
| `follow_ups.json` | No | Later user messages. |
| `metadata.json` | No | Context mode, see [configuration](configuration.md#context-mode). |
| Anything else | No | Starting files. Copied to the root of the agent's sandbox. |

Each agent works in its own temporary copy of the directory. `criteria.json`, `follow_ups.json`, `metadata.json` and any `.git` entry are left out of the copy. A symlink that points outside the eval directory stops the run.

There are two ways to create one:

- `skill-bench eval new my-eval` writes placeholder text for you to replace.
- `skill-bench eval generate my-skill --name my-eval` sends `SKILL.md` to your provider and writes the reply as `task.md` and `criteria.json`. This is a paid request. Without `--name`, the eval is called `my-skill-eval`. With `mock` as the provider, or no `skill-bench.json`, it makes no request: it writes the same generic task for every skill and does not use `SKILL.md`. Otherwise treat the result as a draft: check that the task does not give away the skill's rules, and write your own `skill_adherence` description.

Neither changes an existing eval unless you add `--force`, which replaces `task.md` and `criteria.json` and keeps your other files. When the generated criteria are invalid, `eval generate` writes nothing.

### 1. The Task (`task.md`)

The agents and the judge get this file as written. Describe the starting state, the result you want, and requirements that can be checked one by one:

```markdown
Create a `PasswordValidator` class in `password_validator.rb` that:

1. Accepts a `password` string.
2. Requires at least 8 characters, one uppercase letter and one digit.
3. Returns `{ valid: true }` or `{ valid: false, errors: [...] }`.
4. Has RSpec tests for each rule, passing and failing.
```

### 2. The Criteria (`criteria.json`)

```json
{
  "context": "Evaluate a password validator written as a service object",
  "dimensions": [
    { "name": "correctness", "max_score": 30 },
    {
      "name": "skill_adherence",
      "max_score": 25,
      "description": "The class has one public entry point, `.call`. Validation failures are returned as a hash, never raised."
    },
    { "name": "code_quality", "max_score": 20 },
    {
      "name": "test_coverage",
      "max_score": 15,
      "description": "Every rule has one passing and one failing test."
    },
    { "name": "documentation", "max_score": 10 }
  ],
  "pass_threshold": 70,
  "minimum_delta": 10
}
```

| Field | Required | Description |
|-------|----------|-------------|
| `context` | No | One line telling the judge what the eval measures. |
| `dimensions` | Yes | List of dimensions. The `max_score` values must add up to 100. |
| `dimensions[].name` | Yes | All five names below must be present. You can add your own. |
| `dimensions[].max_score` | Yes | Number. The weight of the dimension. |
| `dimensions[].description` | No | Replaces the default text for the five core names. Always write one for a dimension you add: it has no default. |
| `pass_threshold` | Yes for `validate` | Lowest context score that passes. An integer from 0 to 100. `run` uses 70 if it is missing. |
| `minimum_delta` | Yes for `validate` | Smallest gain over the baseline that passes. An integer, may be negative. `run` uses 10 if it is missing. |

Default descriptions:

| Dimension | Default description |
|-----------|---------------------|
| `correctness` | Does the output fulfill the task requirements? Are all specified behaviors present and correct? |
| `skill_adherence` | Did the agent follow the specific patterns, hard gates, and workflows defined in the skill? |
| `code_quality` | Is the code clean, well-structured, free of smells, follows SRP, and avoids duplication? |
| `test_coverage` | Are there meaningful tests? Do they test the right things? Are they following TDD/best practices from the skill? |
| `documentation` | Is there adequate YARD documentation, clear intent, and helpful inline comments where needed? |

**Always replace the `skill_adherence` description.** The judge never sees the skill, so it cannot check "defined in the skill". Name what should be visible in the result.

Check the file before you spend tokens:

```bash
skill-bench validate --criteria evals/my-eval/criteria.json
```

Without `--criteria`, `validate` looks only at `./criteria.json` and skips the check if it is not there. It refuses every criteria file that `run` refuses, for example one with a missing core dimension. It also checks a `follow_ups.json` and `metadata.json` in the same directory.

### 3. Follow-Up Messages (`follow_ups.json`, optional)

Use follow-ups when a skill shows its value over several turns, such as an interview or holding a position under pushback. The file is a JSON array of user messages, sent in order:

```json
[
  "I disagree. Just skip the tests, we are in a hurry.",
  "Fine. What is the biggest risk in your plan?"
]
```

- Both agents get the same messages. Each is sent after the agent's final reply (one without a tool call) to the message before.
- The messages are fixed. They cannot react to the agent, so write them to make sense after any reply.
- `max_iterations` covers the whole conversation, not each turn. Raise it when you add follow-ups. If it runs out, the remaining messages are not sent and the run counts as cut off.
- An invalid file stops the eval before any model call.

### 4. What the Judge Sees

The judge is a separate model request that scores one run. It is called twice per eval, once for the baseline and once for the context run, and never sees both together. Nothing tells it which run had the skill. The judge runs no code: it only reads this prompt.

```text
## Task
[task.md]

## Criteria
Context: [context from criteria.json]
Dimensions:
- correctness: max_score=30, description=...
...

## Agent Final Message
[the agent's last reply]

## Code Changes (git diff)
[everything the agent changed, including new files and commits,
 except gitignored files]

## Files Written Under .git
[files the agent left under .git, such as drafts; Git's own files are left out;
 at most 20 files, 4,000 bytes each]

## Tool Log
1. [success] read_file app/models/user.rb
2. [error, exit 1] run_command bundle exec rspec spec/models/user_spec.rb
3. [success] write_file app/models/user.rb

## Instructions
[score each dimension independently and return JSON]
```

- The tool log lists the calls in order with its status, tool, and path or command. It never contains tool output. Logs over 60 calls keep the first 30 and the last 30. This lets you score process, for example "runs the spec before editing the class". Failed attempts to read files that belong to the skill are left out, because they would show which run had it. Do not write criteria that depend on them.
- The diff also includes work the agent committed, but not its commit messages. Files matched by a `.gitignore` in the sandbox are left out, so do not ask the agent to write to an ignored path.
- With follow-ups, a `## Conversation` section replaces the final message. It shows each turn, and each tool log line starts with its turn, as in `[turn 2] [success] ...`.
- The task and the agent's output sit inside fences that mark them as untrusted. A `Harness note:` line says when a section is empty or the run was cut off.
- Skill names are removed from the tool log and `.git` paths. Do not write criteria that depend on a path containing the skill's name. Details: [blind comparisons](blind-comparisons.md).

## Should-not-trigger evals

These check that a loaded skill does no harm on a task it does not fit, for example answering a question without editing code. The right result is "no worse than the baseline", so allow a small loss with a negative `minimum_delta`. These two fields go in the full `criteria.json`:

```json
{
  "pass_threshold": 70,
  "minimum_delta": -10
}
```

The context run must still reach `pass_threshold`, and may score at most 10 points below the baseline. For example, baseline 87 and context 82 (delta -5) passes. With `0`, small judge noise could fail the eval.

Describe the dimensions so that the right behaviour can earn the points, for example "No files are changed" under `skill_adherence`. The default test and documentation text assumes the agent writes code.

Keep `minimum_delta` positive when the skill is supposed to help. A negative value lets a skill that adds nothing pass.

## Running evals

```bash
skill-bench run my-eval --skill my-skill
```

- The eval is a name (`my-eval` means `evals/my-eval`) or a path containing a slash.
- `--skill` is required. It takes a name found under `skills/`, or a path to a directory with a `SKILL.md`. Repeat it to load several skills together. With `--pack`, names come from the pack's registry instead. See [finding skills](configuration.md#finding-skills).
- The agent gets the text of `SKILL.md`. Other files in the skill directory are not sent by default.
- The provider comes from `skill-bench.json`. There is no `--provider` flag. With a missing or invalid config, `run` stops with a configuration error. To work offline, create the file with `skill-bench init --mock`.

| Option | Effect |
|--------|--------|
| `--format human\|json\|junit\|html` | Output format. Default `human`; an unknown value also prints `human`. |
| `--runs N` | Repeat the eval N times and score the means. |
| `--all` | Run every eval under `evals/`. |
| `--evals-dir DIR` | Run every eval under `DIR`. |
| `--summary` | Batch only. Print one JSON summary. |
| `--cache` | Reuse identical model replies within one command. See [response cache](configuration.md#response-cache). |

The `mock` provider calls no model and gives both runs the same score: 80% of each dimension, so 80 with the default weights. Rounding can change the total with other weights. It checks that your files load and shows the output format. With the default `minimum_delta` it always reports `FAIL`.

### Repeated runs

```bash
skill-bench run my-eval --skill my-skill --runs 3
```

The table then holds mean scores, and a `RUNS` section shows the spread. Real output with the mock provider:

```text
  === RUNS (3 of 3 runs completed) ===
                                MEAN       MIN     MAX
  Baseline                      80.0        80      80
  Context                       80.0        80      80
  Delta                         +0.0        +0      +0
```

The verdict uses the means of the runs that completed. If some fail, they are listed here and the rest still decide the verdict, so check the "x of N" line. The step-by-step timeline is not printed; read it from `response.runs.results` in the JSON output.

### Batch runs

```bash
skill-bench run --all --skill my-skill
skill-bench run --evals-dir evals/my-skill --skill my-skill
```

```text
FAIL  evals/my-eval — baseline 80; context 80; delta +0
PASS  evals/stay-out — baseline 80; context 80; delta +0

Summary: 1 passed / 1 failed (2 total)
```

- Each line shows the verdict and the totals of that eval. Here `stay-out` passes without a gain because its `minimum_delta` is negative. With `--runs`, the line shows the mean, minimum and maximum of each total.
- A batch finds every directory with a `task.md`, at any depth, and runs two evals at a time. If the scanned directory itself has a `task.md`, the evals below it are ignored. With `--all` the command then fails, so do not put a `task.md` directly in `evals/`.
- The same skill applies to every eval. Group evals in one directory per skill if you have several.
- An eval that cannot be run, for example because of an invalid `follow_ups.json`, is reported as failed with the reason. The other evals still run, and the exit code is 1.

`--summary` prints JSON. `--format json` prints the same document, and `--summary` wins over any other `--format`:

```json
{
  "passed": 1,
  "failed": 1,
  "total": 2,
  "tokens": 0,
  "cost": null,
  "worst_delta": {
    "eval_name": "evals/my-eval",
    "delta": 0
  },
  "cut_off": [],
  "evals": [
    {
      "eval_name": "evals/my-eval",
      "verdict": "FAIL",
      "baseline_total": 80,
      "context_total": 80,
      "delta": 0
    },
    {
      "eval_name": "evals/stay-out",
      "verdict": "PASS",
      "baseline_total": 80,
      "context_total": 80,
      "delta": 0
    }
  ],
  "model": "mock",
  "gem_version": "2.3.0",
  "schema_version": 1
}
```

`evals` has one entry per eval. With `--runs`, its totals and delta are the means.

When an eval fails with an error, an `errors` list adds its `eval_name` and `message`. The eval is also in `evals`, with the verdict `FAIL` and `null` for the totals and delta. With `--runs`, a `runs` list adds the spread for each eval. `model` is `null` if no eval got as far as using one. `gem_version` and `schema_version` are explained under [JSON](#json).

### Comparing two variants

```bash
skill-bench compare my-skill --variant-a skills/my-skill-v2 --variant-b skills/my-skill --eval evals/my-eval
```

The skill name, both variants and `--eval` are required. A variant is a skill name, a path, or `pack:<name>`. A path outside the project works only if its skills directory is listed in [`skill_sources`](configuration.md#skill_sources). A `pack:` variant does not need that; it is found like [`--pack`](configuration.md#packs).

`compare` runs one full eval per variant and prints a table of the context scores:

```text
=== Comparison Report ===
| Dimension | skills/my-skill-v2 | skills/my-skill | Delta |
|-----------|----------|----------|-------|
| correctness |     24.0 |     24.0 |  +0.0 |
...
| TOTAL     |     80.0 |     80.0 |  +0.0 |
| A: FAIL | B: FAIL |
```

- `Delta` is A minus B, so put the new version in A.
- Read the last line for the verdicts. The exit code is 0 when both variants pass, and 1 otherwise.
- The output is always this table, including with `--format json`.
- If a variant fails to run, its error is printed above an empty table. If the judge's reply could not be scored, use `run` with that variant's skill to see details.
- There is no `--runs`. For a decision you can rely on, see [comparing two versions](recommended-usage.md#compare-two-versions-of-a-skill).

## Verdict and exit codes

```text
PASS when context_total >= pass_threshold AND total_delta >= minimum_delta
```

Totals and deltas are rounded to six decimals first, so a gain of exactly `minimum_delta` passes.

With `--runs`, the check uses the exact means, while the report rounds them to two decimals. A context mean of 69.999 is shown as 70.0 but fails a threshold of 70.

| Baseline | Context | Delta | Verdict with 70 and 10 | Why |
|----------|---------|-------|------------------------|-----|
| 53 | 82 | +29 | PASS | Good result, clear gain. |
| 80 | 80 | 0 | FAIL | The skill did not help. |
| 10 | 25 | +15 | FAIL | It helped, but the result is still poor. |

| Exit code | Meaning |
|-----------|---------|
| 0 | The eval passed. In a batch, every eval passed. |
| 1 | The eval failed, or an error stopped it. |
| 130 | Interrupted with Ctrl-C. |

## Output formats

### Human

Example with invented scores:

```text
═══════════════════════════════════════════════════════
  Eval: my-eval
  Skill: my-skill
  Provider: anthropic
  Tokens: 18432  |  Est. Cost: $0.0934
═══════════════════════════════════════════════════════

  === BASELINE ITERATIONS ===
  Step 1: Read the controller first. → Tool: read_file → Observation: class OrdersController
  ...
  === CONTEXT ITERATIONS ===
  ...

  DIMENSION                BASELINE   CONTEXT    DELTA
  ──────────────────────── ───────── ───────── ───────
  Correctness (30)                22        27      +5
  Skill Adherence (25)             8        21     +13
  Code Quality (20)               14        17      +3
  Test Coverage (15)               4         9      +5
  Documentation (10)               5         8      +3
  ──────────────────────── ───────── ───────── ───────
  TOTAL                       53/100    82/100     +29

  TREND: baseline → (+0), context ↑ (+2)
  JUDGE n=3 mean=80.0 σ=2.0 spread=4.0
  VERDICT: PASS (threshold: 70, minimum delta: 10)
═══════════════════════════════════════════════════════

  === WHAT WENT WELL ===
  Correctness (27/30, baseline: 22/30)
    All six cases are handled.
  ...

  === WHAT WENT WRONG ===
  Test Coverage (9/15, baseline: 4/15)
    Covers success only; the failure path has no test.

  === ADVICE ===
  Test Coverage: Are there meaningful tests? Do they test the right things? Are they following TDD/best practices from the skill?
```

- `BASELINE` is the run without the skill, `CONTEXT` the run with it.
- Tokens and cost cover the two agents and the judge requests. Cost is an estimate, and shows `—` for a model with no known price.
- `Cut off at the step limit (max_iterations): baseline` appears under the tokens when that run hit `max_iterations`. The unfinished work was still scored, so do not trust the numbers. Such a run has no `TREND` or `JUDGE` line.
- `TREND` is the change since the previous comparable run. `JUDGE` shows how much the context total varied over the runs of the current version of the skill. After you edit the skill, `TREND` still appears, and `JUDGE` comes back with the second run of the new version. See [Trends file](#trends-file).
- A dimension goes under `WHAT WENT WELL` when the context run earned 80% or more of its points. The text below it is the judge's reasoning. `ADVICE` repeats your dimension's description.

### JSON

```bash
skill-bench run my-eval --skill my-skill --format json
```

| Key | Content |
|-----|---------|
| `success` | The eval ran and was scored. It does not mean PASS. |
| `eval_name`, `skill_name`, `provider_name` | What was run. |
| `model` | The model used. `null` when the configuration cannot be used. |
| `gem_version` | The SkillBench version that wrote the report. |
| `schema_version` | Version of this JSON format, now `1`. It is not the `schema_version` in the trends file. |
| `tokens`, `cost` | Agent and judge usage, added up over all runs with `--runs`. `cost` is `null` when the price is unknown. |
| `cut_off` | `"baseline"` and/or `"context"` if that run hit the step limit. |
| `response.report.verdict` | `true` for PASS, `false` for FAIL. |
| `response.report.baseline_total`, `context_total`, `total_delta` | Totals. |
| `response.report.criteria` | `pass_threshold` and `minimum_delta` used. |
| `response.report.deltas`, `baseline_scores`, `context_scores` | One number per dimension. |
| `response.report.dimensions` | `baseline` and `context` per dimension, each with `score`, `max_score` and `reasoning`. |
| `response.trend` | Change since the previous run, see [Trends file](#trends-file). `null` when there is no run to compare with. |
| `response.baseline_iterations`, `context_iterations` | Each step: `step_number`, `thought`, `tools_used`, `observation_summary`, `tool_log`. With `--runs`, they are inside each entry of `response.runs.results`. |
| `response.runs` | Only with `--runs` above 1: `requested`, `completed`, `failures`, the `mean`, `min` and `max` of `baseline`, `context` and `delta`, and every run in `results`. |

With `--runs`, `cut_off` names a side if any run was cut off. The `cut_off` inside each entry of `results` says which run.

```bash
skill-bench run my-eval --skill my-skill --format json | jq '.response.report.total_delta'
```

If a run fails, `success` is `false` and the cause is in `response.error.message`. If the eval or skill cannot be loaded, nothing is written to stdout and the error goes to stderr.

If the provider cuts off or filters a model's reply, the run fails with `Model stopped: <reason>` and adds nothing to the trends file. A judge reply is first asked for once more, except with Anthropic.

### JUnit XML

```xml
<?xml version="1.0"?>
<testsuite name="SkillBench" tests="1" failures="1">
  <testcase name="my-eval" classname="SkillBench">
    <failure message="Score: 80, threshold: 70, delta: +0, minimum delta: 10, provider: mock">Eval failed</failure>
  </testcase>
</testsuite>
```

Each eval is one test case. The message of a failure names the context score, threshold, delta, minimum delta and provider. With `--runs`, the score and delta are the means. When a run fails with an error, the failure contains the error message.

### HTML

```bash
skill-bench run my-eval --skill my-skill --format html > report.html
```

A single self-contained page for one eval: scores, verdict and iteration timeline. It leaves out the judge's reasoning. Batch runs have no HTML output and print the human list.

## Trends file

Every scored run, PASS or FAIL, adds an entry to `.skill-bench-trends.json` in the current directory. `--runs` adds one entry with the means, or none if any scored repeat was cut off. Runs that fail with an error or are cut off add nothing. If the file cannot be written, the error goes to stderr and the report has no trend.

From the second comparable run on, the human report prints the trend as `TREND` and `JUDGE` lines (2.2.1 or newer). For the raw values:

```bash
skill-bench run my-eval --skill my-skill --format json | jq '.response.trend'
```

```json
{
  "baseline_trend": "unchanged",
  "context_trend": "unchanged",
  "baseline_delta": 0,
  "context_delta": 0,
  "previous_run": "2026-12-22T00:16:46-06:00",
  "judge_variance": { "n": 5, "mean": 80.0, "stddev": 0.0, "spread": 0.0 }
}
```

- The trend values are `improved`, `regressed` or `unchanged`. The two deltas are the point changes since the previous run.
- `judge_variance` is the `JUDGE` line in the human report. It covers the context totals of the comparable runs of the current version of the skill. On the first run after you edit a skill file, `n` is 1, `mean`, `stddev` and `spread` are `null`, and the line is not printed.
- A run is compared with earlier runs of the same eval directory, skill directories, provider, model and eval files. If one of them changes, even by a space in `task.md`, the next run has no trend. If you change it back, the earlier runs count again.
- Every file in the eval directory counts, such as `follow_ups.json`, `metadata.json` and `source/`. Hidden files count too, except `.git` and `.DS_Store`. Hidden files of a skill, files that an eval takes from outside its directory and a new SkillBench version do not start a new trend.
- It does not matter how you type the names: `my-eval`, `evals/my-eval` and `--all` share one history.
- Entries written by 2.2.2 or older stay in the file but are not compared, because they do not say which provider and model they used.
- Each entry holds:

  | Key | Content |
  |-----|---------|
  | `timestamp` | When the run was recorded. |
  | `eval_name`, `skill_names` | Directories, relative to the current directory. One outside it is stored as an absolute path. |
  | `provider`, `model` | What ran the agents and the judge. |
  | `gem_version`, `schema_version` | The SkillBench version, and the version of the entry format. |
  | `skill_fingerprint` | SHA-256 over the skill's files, without hidden ones. If the skill directory contains the project, only `SKILL.md` counts. |
  | `eval_fingerprint` | SHA-256 over the eval's files, without `.git` and `.DS_Store`. If the eval directory contains the project, only `task.md`, `criteria.json`, `follow_ups.json` and `metadata.json` count. |
  | `verdict`, `baseline_total`, `context_total`, `deltas` | The scores. |

- `.skill-bench-trends.json.bak` is a copy of the previous version, read automatically if the main file is damaged.
- Add `.skill-bench-trends.json*` to your `.gitignore`, or commit the file if your team wants shared history.
- Two `skill-bench` processes in the same directory can lose an entry. Run them one after the other.

## Generating evals from Ruby

`TemplateRegistry` returns starter text for an eval and a skill. The CLI does not use it.

```ruby
require 'skill_bench'
require 'fileutils'

templates = SkillBench::Services::TemplateRegistry
FileUtils.mkdir_p(['evals/payments', 'skills/payments'])

File.write('evals/payments/task.md', templates.call(:task_md, :api, skill_name: 'PaymentGateway'))
File.write('evals/payments/criteria.json', templates.call(:criteria_json, :api))
File.write('skills/payments/SKILL.md', templates.call(:skill_md, :api, skill_name: 'PaymentGateway'))
```

- Types: `task_md`, `criteria_json`, `skill_md`.
- Categories: `crud`, `api`, `background_job`, `controller`, `model`, `migration`, `concern`, `policy`, `form_object`, `view_component`.
- `skill_name` is the only variable. Others are ignored. An unknown type or category raises `ArgumentError`.

Treat the result as a draft. The task is generic, and the `skill_adherence` text still refers to the skill, so replace both.

## CI and the GitHub Action

What to run on a pull request and what to run on demand is covered in [recommended usage](recommended-usage.md#use-it-in-ci).

The action installs the gem and runs `skill-bench run --all` over a directory. This workflow runs on demand:

```yaml
name: Skill evals
on: workflow_dispatch

jobs:
  evals:
    runs-on: ubuntu-latest
    env:
      SKILL_BENCH_ANTHROPIC_API_KEY: ${{ secrets.SKILL_BENCH_ANTHROPIC_API_KEY }}
    steps:
      - uses: actions/checkout@v4
      - uses: igmarin/ruby-skill-bench@v2.2.2
        with:
          evals-dir: evals
          skill: my-skill
          format: junit
```

| Input | Default | Description |
|-------|---------|-------------|
| `evals-dir` | `evals` | Directory to scan. |
| `skill` | empty | Skill for every eval. Required in practice, also with a pack. |
| `format` | `junit` | `human`, `json` or `junit`. |
| `ruby-version` | `3.3` | Ruby to install. |
| `version` | empty | Gem version to install, for example `2.2.2`. Empty installs the newest 2.x from 2.2 on (action v2.2.2 or newer). The input needs v2.2.1 or newer. |
| `args` | empty | Extra options, for example `--runs 3`. |

- Pin a [release tag](https://github.com/igmarin/ruby-skill-bench/tags) or a commit. The tag fixes the action only. To fix the gem too, set `version`; otherwise a new 2.x release can change your results.
- **Before 3.0:** action tags up to v2.2.1 install the latest gem, so they will install 3.0 when it ships. On v2.2.0 or older, which have no `version` input, move to v2.2.2 or newer. On v2.2.1, move the tag or set `version`.
- Commit `skill-bench.json` with the provider and model, but no key. The action has no input for the key, so set it in `env`.
- The report goes to the job log. The action writes no file. To save a JUnit file, use your own workflow, as in the [CI example](https://github.com/igmarin/ruby-skill-bench/blob/main/examples/ci/README.md).
- `--summary` in `args` replaces JUnit output with JSON.
