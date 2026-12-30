# Configuration

SkillBench reads `skill-bench.json` from the directory you run it in. Create it with `skill-bench init --<provider>`:

```bash
skill-bench init --openai
export SKILL_BENCH_OPENAI_API_KEY="your-key"
skill-bench validate
```

`init` writes this file:

```json
{
  "provider": "openai",
  "max_execution_time": 30,
  "config": {
    "api_key": null,
    "model": "gpt-6-luna"
  }
}
```

Leave `api_key` as `null` and keep the key in an environment variable. If you do put a key in the file, add `skill-bench.json` to your `.gitignore`; `init` does not do it for you.

Contents:

- [Keys in skill-bench.json](#keys-in-skill-benchjson)
- [Precedence](#precedence)
- [Providers](#providers)
- [URLs, endpoints and regions](#urls-endpoints-and-regions)
- [Commands the agent may run](#commands-the-agent-may-run)
- [Finding skills](#finding-skills)
- [Context mode](#context-mode)
- [Response cache](#response-cache)
- [Checking your setup](#checking-your-setup)
- [Troubleshooting](#troubleshooting)

## Keys in skill-bench.json

Top level:

| Key | Default | What it does |
|---|---|---|
| `provider` | required | The provider for the agents and the judge. See [Providers](#providers). |
| `config` | `{}` | Settings for that provider. See the next table. |
| `providers` | `{}` | Extra settings, keyed by provider name. Rarely needed. See [URLs, endpoints and regions](#urls-endpoints-and-regions). |
| `max_execution_time` | `30` | Seconds one agent command may run, including the wait for its output. |
| `allowed_commands` | none | Commands the agent may run. |
| `allow_host_execution` | `false` | Lets those commands run on your machine when Docker is not active. |
| `command_argument_constraints` | `{}` | Arguments to refuse, per command. |
| `skill_sources` | `{}` | Extra directories to search for skills. |

The four command settings are type-checked: `allow_host_execution` is `true` or `false` without quotes, `allowed_commands` is an array, `command_argument_constraints` is an object whose values are arrays of texts (no nested arrays or objects), and `max_execution_time` is a number above zero (`validate` asks for a whole number). With a wrong type, SkillBench prints a warning and refuses every command. `null` counts as not set.

Inside `config`:

| Key | What it does |
|---|---|
| `api_key` | Provider key. An environment variable wins over it. |
| `model` | Model for both the agents and the judge. |
| `max_iterations` | Most steps one agent may take, across all its turns. Default 25. |
| `base_url`, `request_path` | Address of an OpenAI-compatible gateway. Azure sends nothing there, but [still checks `base_url`](#urls-endpoints-and-regions). |
| `endpoint`, `api_version` | Azure only. |
| `location`, `project_id` | Gemini. Bedrock uses `location` as its region. |
| `allow_insecure_base_url` | Permits `http://` to a host other than localhost. |

SkillBench warns on stderr about unknown keys at the top level or inside `config` in the project and home files. The warning names the file and key (not the value) and suggests a similar known key when possible. Unknown keys are still ignored, and the warning does not change the command's exit code. In particular, `model` at the top level has no effect; put it under `config`. The user-defined names under `providers`, `skill_sources` and `command_argument_constraints` are not checked for unknown keys. There is no setting for temperature or HTTP timeouts.

## Precedence

For `api_key`, `model`, `base_url`, `endpoint`, `api_version`, `location` and `project_id`, the first one that is not empty wins. `validate`, the agents and the judge use the same order:

1. `SKILL_BENCH_<PROVIDER>_<SETTING>`, for example `SKILL_BENCH_OPENAI_API_KEY`
2. `SKILL_BENCH_AZURE_OPENAI_<SETTING>` for `azure`, or `SKILL_BENCH_BEDROCK_REGION`
3. `<PROVIDER>_<SETTING>`, for example `OPENAI_API_KEY`
4. The setting under `config` in `./skill-bench.json`
5. The vendor's own name: `AZURE_OPENAI_<SETTING>` for `azure`; `AWS_BEARER_TOKEN_BEDROCK` (key) and `AWS_REGION` for `bedrock`
6. For the model only: a model in the home file, then the provider's default

The vendor's own names come after the file because they are often exported for other tools.

For the other top-level settings, `./skill-bench.json` wins over `~/skill-bench.json`, which wins over the built-in defaults.

The home file is named `~/skill-bench.json`, with no leading dot. Use it for shared settings such as `allowed_commands` or `skill_sources`. (`init` writes `max_execution_time` into every project file, so a value in the home file has no effect until you remove that line.) It does not supply the provider or the API key for a run, so every project still needs its own `skill-bench.json`.

## Providers

`<PROVIDER>` in a variable name is the provider name in capitals. Each variable also works without the `SKILL_BENCH_` prefix, for example `OPENAI_API_KEY`. If both are set, the one with the prefix wins.

| `provider` | Key variable | Default model | Also needs |
|---|---|---|---|
| `openai` | `SKILL_BENCH_OPENAI_API_KEY` | `gpt-6-luna` | [a model that supports tools](#openai) |
| `anthropic` | `SKILL_BENCH_ANTHROPIC_API_KEY` | `claude-sonnet-5-6` | |
| `gemini` | `SKILL_BENCH_GEMINI_API_KEY` | `gemini-3.8-flash` | [project and location](#gemini) |
| `azure` | `SKILL_BENCH_AZURE_API_KEY` | `gpt-4` | [endpoint and deployment name](#azure) |
| `ollama` | none needed | `qwen:7b` | [a server address, if not localhost](#ollama) |
| `groq` | `SKILL_BENCH_GROQ_API_KEY` | `openai/gpt-oss-120b` | |
| `deepseek` | `SKILL_BENCH_DEEPSEEK_API_KEY` | `deepseek-flash` | |
| `mistral` | `SKILL_BENCH_MISTRAL_API_KEY` | `mistral-large-latest` | |
| `opencode` | `SKILL_BENCH_OPENCODE_API_KEY` | none usable | [your own endpoint and model](#opencode) |
| `openrouter` | `SKILL_BENCH_OPENROUTER_API_KEY` | `anthropic/claude-sonnet-5.6` | |
| `xai` | `SKILL_BENCH_XAI_API_KEY` | `grok-4` | |
| `bedrock` | `SKILL_BENCH_BEDROCK_API_KEY` | `amazon.nova-lite-v1:0` | [a region, if not `us-east-1`](#bedrock) |
| `mock` | none | | Offline. Runs no agent and gives fixed scores. |

Set `config.model` yourself instead of relying on a default. It keeps your scores tied to one model, and providers retire old model names. `init` writes the default into your file, so a file from an older version can still name a retired model.

## URLs, endpoints and regions

Write `base_url`, `request_path`, `endpoint`, `api_version`, `location`, `project_id` and `allow_insecure_base_url` under `config`. The agents and the judge both use them:

```json
{
  "provider": "openai",
  "config": {
    "model": "gpt-6-luna",
    "base_url": "https://gateway.example.com"
  }
}
```

Except for `request_path` and `allow_insecure_base_url`, you can also set them with `SKILL_BENCH_<PROVIDER>_<SETTING>`, for example `SKILL_BENCH_OPENAI_BASE_URL`. These variables win over the file, see [Precedence](#precedence).

Do not put them under `providers.<name>`. Only `request_path`, `allow_insecure_base_url` and Ollama's `base_url` are read there.

Rules for a base URL:

- It must be an absolute `http` or `https` URL.
- An empty or blank `base_url` or `request_path` counts as unset.
- With a key, `http` is allowed only for localhost, unless you set `allow_insecure_base_url` to `true`. The check does not cover a full URL in `request_path`, so use `https` there.
- Give the host only. A path such as `/v1` in `base_url` is dropped. To use another path, set `request_path`.
- Azure does not use `base_url` or `request_path` for requests. It builds its address from `endpoint`, and its path from the model and `api_version`. A `base_url` is still checked against these rules, so one that breaks them stops the run; remove it.

### OpenAI

SkillBench uses the Chat Completions API, and the agents need tools. OpenAI does not support tools there for every model: `gpt-6-astra` and `gpt-6.1-sol`, for example, need the Responses API, which SkillBench does not use. For `gpt-6-luna` and `gpt-6-sol`, SkillBench turns reasoning off in the agents' requests, because they accept tools only that way. The judge keeps the model's default.

OpenAI shuts down `gpt-4o`, the default of earlier versions, `gpt-4o-mini`, `gpt-4.1` and `gpt-4.1-mini` on January 14, 2027. Upgrading SkillBench does not change your `skill-bench.json`. If it names one of them, or a dated snapshot such as `gpt-4o-2024-08-06`, change `config.model` to `gpt-6-luna`. If `SKILL_BENCH_OPENAI_MODEL` or `OPENAI_MODEL` is set, change or unset it too, because it wins over the file. Until then, `run`, `compare`, `eval generate` and `validate` print a warning on stderr.

### Azure

`config.model` is your deployment name, not the model name.

```json
{
  "provider": "azure",
  "config": {
    "model": "my-deployment",
    "endpoint": "https://my-resource.openai.azure.com"
  }
}
```

Set the key with `SKILL_BENCH_AZURE_API_KEY`. The API version defaults to `2024-02-15-preview`; to change it, set `api_version` under `config`.

The Azure names `AZURE_OPENAI_API_KEY`, `AZURE_OPENAI_ENDPOINT`, `AZURE_OPENAI_API_VERSION` and `AZURE_OPENAI_MODEL` work too, for settings that are not in the file. `init --azure` writes a model, so remove it to use `AZURE_OPENAI_MODEL`. With the prefix `SKILL_BENCH_` they win over the file.

### Gemini

Requests go to the Vertex AI endpoint, with the key as a Bearer token. `init --gemini` writes the location `global`, because the default model is not served from `us-central1`. If you switch an older file to this model, change `location` too.

```bash
export SKILL_BENCH_GEMINI_API_KEY="your-token"
export SKILL_BENCH_GEMINI_PROJECT_ID="my-project"
export SKILL_BENCH_GEMINI_LOCATION="global"
```

Set the location, unless `init --gemini` wrote it to your file.

### Ollama

Ollama needs no key. The server defaults to `http://localhost:11434`; for another one, set `base_url`:

```json
{
  "provider": "ollama",
  "config": {
    "model": "qwen:7b",
    "base_url": "http://192.168.1.5:11434"
  }
}
```

`SKILL_BENCH_OLLAMA_BASE_URL` wins over the file. An address under `providers.ollama` still works, and is used when neither is set.

If your server is behind a proxy that wants a key, set `SKILL_BENCH_OLLAMA_API_KEY`. The [rules for a base URL](#urls-endpoints-and-regions) then apply, so `http` to another machine also needs `"allow_insecure_base_url": true`.

### Groq

Requests go to `https://api.groq.com/openai/v1/chat/completions`. If you set your own `base_url`, the path is `/chat/completions`; set `request_path` for another one.

### OpenCode

OpenCode has no public LLM API. This provider is for your own OpenAI-compatible endpoint, such as LiteLLM or vLLM. Set the model in `config.model` and the rest in the environment:

```bash
export SKILL_BENCH_OPENCODE_API_KEY="your-key"
export SKILL_BENCH_OPENCODE_BASE_URL="https://llm.example.com"
```

### Bedrock

Uses a Bedrock API key and the OpenAI-compatible Runtime path. IAM (SigV4) signing is not supported.

The region defaults to `us-east-1`. For another one, set `location`:

```json
{
  "provider": "bedrock",
  "config": {
    "model": "amazon.nova-lite-v1:0",
    "location": "eu-west-1"
  }
}
```

`AWS_BEARER_TOKEN_BEDROCK` and `AWS_REGION` are read when the file has no `api_key` or `location`. `init --bedrock` writes a `location`, so remove it to use `AWS_REGION`, or set `SKILL_BENCH_BEDROCK_REGION`, which wins over the file.

## Commands the agent may run

The agent always has tools to read and write files in a temporary copy of the eval directory. It can use its command tool only for commands you allow:

```json
{
  "provider": "openai",
  "max_execution_time": 60,
  "allowed_commands": ["rspec"],
  "command_argument_constraints": {
    "rspec": ["--require"]
  }
}
```

While Docker is running, commands always go to the container, and RSpec is [not in the image](docker.md#what-is-in-the-image). To run this example on your machine instead, stop Docker and add `"allow_host_execution": true`. Read the [threat model](https://github.com/igmarin/ruby-skill-bench/blob/main/SECURITY.md#threat-model) first.

A command runs only if it passes these checks, in this order:

1. **It is not on the blocklist.** Shells, `ruby`, `python`, `node`, `curl`, `sudo` and similar names are refused even if you allow them. A full path such as `/bin/sh` is not caught. The full list is `DANGEROUS_COMMANDS` in [`constants.rb`](https://github.com/igmarin/ruby-skill-bench/blob/main/lib/skill_bench/constants.rb).
2. **It is in `allowed_commands`.**
3. **No argument contains a text listed for it in `command_argument_constraints`.** The text can match anywhere in the argument, so `-r` would also refuse `spec/my-rails_spec.rb`.
4. **It has somewhere to run.** With Docker running, that is a [container without network or project gems](docker.md). Without Docker, it is your machine, and only if `allow_host_execution` is `true`.

There is no shell, so pipes, `&&` and `$VARS` do not work.

The agent gets the first 50,000 bytes of a command's stdout and the first 50,000 bytes of its stderr. The same limit applies to each file it reads. When something is cut, a line such as `[truncated: first 50000 of 60000 bytes shown]` gives the original size. There is no setting for this limit.

`max_execution_time` covers the command and its output, so a background process that holds the output open causes a timeout. On your machine, a timeout stops the command and every process in its process group. In a container, the command has the same time limit inside the container. The limit does not stop:

- on your machine, a process started by the command that moves to its own process group or session, or a background process that does not hold the output open when its command ends in time;
- in a container, a background process whose command has ended. It can run until the container stops, at the end of that agent's run.

See the [threat model](https://github.com/igmarin/ruby-skill-bench/blob/main/SECURITY.md#what-it-does-not-protect-against).

Both name checks look at the first word only. Allowing `bundle`, `rake`, `find`, `env` or `git` lets the agent run almost anything through them. Leave `allowed_commands` out unless the eval needs a command.

## Finding skills

`--skill` takes a name or a path:

| Value | How it is found |
|---|---|
| `my-service` | Any directory with that name and a `SKILL.md`, at any depth under `skills/` and every `skill_sources` directory. |
| `skills/my-service` | Contains a `/`, so it is a path to the skill directory or its `SKILL.md`. It must be inside the current directory or a `skill_sources` directory. Symlinks are followed. |

### `skill_sources`

Use `skill_sources` for skills in other repositories. The names are labels; the values are paths, relative to the directory you run in. `~` is not expanded.

```json
{
  "provider": "openai",
  "skill_sources": {
    "core": "../ruby-core-skills/skills",
    "rails": "../rails-agent-skills/skills"
  }
}
```

There is no priority between the directories. If a name exists twice, the run stops and lists both; use the path of the one you want.

### Packs

`--pack` finds the skill through the `registry.json` of [agent-mcp-runtime](https://github.com/igmarin/agent-mcp-runtime). It ignores `skills/` and `skill_sources`, and still needs `--skill`:

```bash
skill-bench run my-eval --skill code-review --pack rails
```

- The registry is read from `../agent-mcp-runtime/registry.json`. Override it with `--registry-manifest PATH`.
- The pack's repository must already be on disk, in `../<repo>`, `../../<repo>` or `~/.agent-mcp-runtime/cache/<repo>`.
- If the pack does not have the skill, its redirects for moved skills are tried, then the packs it depends on.

`skill-bench compare` accepts `pack:<name>` too, but has no `--registry-manifest` option.

## Context mode

Normally the context agent gets the text of `SKILL.md` and nothing else from the skill directory. To inline more files, add a `metadata.json` to the eval directory:

```json
{
  "context_mode": "skill_bundle_xml"
}
```

- If the eval has a `source/` directory, its files go into the prompts of **both** agents.
- If not, the files of the matching skill directory go into the context agent's prompt only. The directory comes from the eval's path, not from `--skill`:

| Eval path | Skill directory |
|---|---|
| `evals/skills/<skill>/<eval>` | `skills/<skill>/` |
| `evals/skills/<category>/<skill>/<eval>` | `skills/<category>/<skill>/` |
| `evals/workflows/<name>/<eval>` | `workflows/<name>/` |

Only top-level `.md`, `.rb`, `.json`, `.yml`, `.yaml` and `.txt` files inside the current directory are read. Symlinks and files over 50,000 bytes are skipped. If the total is over 1,000,000 bytes, or the directory is outside the current directory, nothing is inlined. A warning on stderr says what was left out and why. These limits do not apply to `SKILL.md` or `task.md`.

## Response cache

`--cache`, or `SKILL_BENCH_CACHE=1`, reuses the reply to an identical request within one command. It is off by default.

It helps with `compare`, where the baseline runs twice with the same input:

```bash
skill-bench compare my-service \
  --variant-a skills/v1/my-service \
  --variant-b skills/v2/my-service \
  --eval evals/my-eval \
  --cache
```

A single `run` gains almost nothing, because judge requests are never identical. Failed requests are not cached. The cache is in memory only, is not used with `--runs` above 1, and reused replies still count in the reported tokens and cost.

## Checking your setup

Run this before you spend tokens. It makes no network calls and exits 1 if a check fails. `doctor` is the same command.

```bash
skill-bench validate --criteria evals/my-eval/criteria.json
```

```text
skill-bench validate

[PASS] criteria      evals/my-eval/criteria.json is valid
[PASS] config        skill-bench.json matches the expected shape
[FAIL] provider key  openai is missing: API Key

1 check(s) failed.
```

Without `--criteria` it looks for `./criteria.json`, and skips that check if there is none.

A pass means the settings are present, not that a run will work. `validate` does not notice:

- a wrong key, model or URL

It can also report a missing model for `azure`, `gemini` or `ollama` when the file has `"model": null`. Set the model, or remove the key.

## Troubleshooting

**`Configuration error: skill-bench.json not found in the current directory`**
SkillBench reads the file from the directory you run in. Change to that directory, or create the file with `skill-bench init --<provider>`, for example `skill-bench init --openai`. To work offline, use `skill-bench init --mock`.

**`Configuration error: skill-bench.json is not valid JSON (line 3, column 7)`**
Often a missing or extra comma. SkillBench names the file, adds the line and column when the JSON parser reports them, and never prints the file's contents.

**`Configuration error: skill-bench.json has no "provider"`**
Add one of the names in [Providers](#providers).

**`Configuration error: API key not found for provider '...'`**
Set the variable named in the message, or `config.api_key`. A key under `providers` or in the home file is not used.

**`Configuration error: Invalid provider name: ...`**
`provider` is misspelled or not supported. See [Providers](#providers).

**`Base URL not set for Opencode`, `AZURE_OPENAI_ENDPOINT not set for Azure` or `GEMINI_PROJECT_ID not set for Gemini`**
Set it under [`config`](#urls-endpoints-and-regions).

**`Insecure provider base_url: refusing to send a credential over cleartext http ...`**
Use `https`, or set `allow_insecure_base_url` to `true` under `config`.

**`API Request failed: 429 - ...`**
Rate limit. SkillBench tries a request up to three times for 429 and temporary server errors, then the run fails. Wait, or check your quota. Other 4xx errors are not retried.

**`Network Error: ...`**
The provider could not be reached. Check your connection and the base URL.

**`Failed to build Docker image ...` or `Failed to start Docker container: ...`**
Docker answers, but the image does not build or the container does not start. The build output is on stderr. You can also [build the image yourself](docker.md#building-the-image). Versions before 2.2.1 show `String does not have #dig method` instead.

**`Symlink ... points outside source directory`**
The eval directory has a symlink to something outside it. Replace the link with a copy.

**`... is a symlink. Remove it first.` or `... is behind a symlink that leads out of the project.`**
`init`, `skill new`, `eval new` and `eval generate` do not write through these links. Use a real file or directory.

**`Skill path escapes project boundary: ...`**
The skill is outside the current directory. Add its `skills` directory to [`skill_sources`](#skill_sources).

**`Skill not found: ...`**
No directory with that name has a `SKILL.md`.

**`Multiple skills found with name '...'`**
Pass the path instead of the name.

**`Skill context is empty. Ensure SKILL.md exists and has content.`**
`SKILL.md` is empty.

**`Registry manifest not found: ...`**
Clone agent-mcp-runtime next to your project, or pass `--registry-manifest`.

The next messages go to the agent as the result of its command. They do not stop the run; look for them in the iteration steps of `--format json` output.

| Message | Fix |
|---|---|
| `No allowed commands configured` | Add `allowed_commands` if the eval needs commands. |
| `Command '...' is not permitted` | Add that command to `allowed_commands`. |
| `Command '...' is blocked for security reasons` | It is on the blocklist and cannot be allowed. |
| `Command execution refused: no sandbox isolation is active ...` | Start Docker, or accept the risk of `allow_host_execution`. |
| `Command execution timed out after 30 seconds` | Raise `max_execution_time`. If the command itself is fast, it may have left a background process that holds its output open. |
