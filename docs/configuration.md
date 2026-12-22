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
    "model": "gpt-4o"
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
| `providers` | `{}` | Extra settings, keyed by provider name. The judge reads its URL, endpoint and region here. See [URLs, endpoints and regions](#urls-endpoints-and-regions). |
| `max_execution_time` | `30` | Seconds one agent command may run. |
| `allowed_commands` | none | Commands the agent may run. |
| `allow_host_execution` | `false` | Lets those commands run on your machine when Docker is not active. |
| `command_argument_constraints` | `{}` | Arguments to refuse, per command. |
| `skill_sources` | `{}` | Extra directories to search for skills. |

Inside `config`:

| Key | What it does |
|---|---|
| `api_key` | Provider key. An environment variable wins over it. |
| `model` | Model for both the agents and the judge. |
| `max_iterations` | Most steps one agent may take, across all its turns. Default 25. |
| `base_url`, `request_path` | Address of an OpenAI-compatible gateway. |
| `endpoint`, `api_version` | Azure only. |
| `location`, `project_id` | Gemini. Bedrock uses `location` as its region. |
| `allow_insecure_base_url` | Permits `http://` to a host other than localhost. |

SkillBench ignores keys it does not know. In particular, `model` at the top level has no effect; put it under `config`. There is no setting for temperature or HTTP timeouts.

## Precedence

For the API key and the model, the first one found wins:

1. `SKILL_BENCH_<PROVIDER>_API_KEY` or `SKILL_BENCH_<PROVIDER>_MODEL`
2. `<PROVIDER>_API_KEY` or `<PROVIDER>_MODEL`
3. `config.api_key` or `config.model` in `./skill-bench.json`
4. For the model only: a model in the home file, then the provider's default

For the other top-level settings, `./skill-bench.json` wins over `~/skill-bench.json`, which wins over the built-in defaults.

The home file is named `~/skill-bench.json`, with no leading dot. Use it for shared settings such as `allowed_commands` or `skill_sources`. (`init` writes `max_execution_time` into every project file, so a value in the home file has no effect until you remove that line.) It does not supply the provider or the API key for a run, so every project still needs its own `skill-bench.json`.

## Providers

`<PROVIDER>` in a variable name is the provider name in capitals. Each variable also works without the `SKILL_BENCH_` prefix, for example `OPENAI_API_KEY`. Set only one of the two forms.

| `provider` | Key variable | Default model | Also needs |
|---|---|---|---|
| `openai` | `SKILL_BENCH_OPENAI_API_KEY` | `gpt-4o` | |
| `anthropic` | `SKILL_BENCH_ANTHROPIC_API_KEY` | `claude-sonnet-5-6` | |
| `gemini` | `SKILL_BENCH_GEMINI_API_KEY` | `gemini-1.5-flash-latest` | [project and location](#gemini) |
| `azure` | `SKILL_BENCH_AZURE_API_KEY` | `gpt-4` | [endpoint and deployment name](#azure) |
| `ollama` | `SKILL_BENCH_OLLAMA_API_KEY` | `qwen:7b` | [any non-empty key](#ollama) |
| `groq` | `SKILL_BENCH_GROQ_API_KEY` | `llama-3.3-70b-versatile` | [a request path](#groq) |
| `deepseek` | `SKILL_BENCH_DEEPSEEK_API_KEY` | `deepseek-chat` | |
| `mistral` | `SKILL_BENCH_MISTRAL_API_KEY` | `mistral-large-latest` | |
| `opencode` | `SKILL_BENCH_OPENCODE_API_KEY` | none usable | [your own endpoint and model](#opencode) |
| `openrouter` | `SKILL_BENCH_OPENROUTER_API_KEY` | `anthropic/claude-3.5-sonnet` | |
| `xai` | `SKILL_BENCH_XAI_API_KEY` | `grok-4` | |
| `bedrock` | `SKILL_BENCH_BEDROCK_API_KEY` | `amazon.nova-lite-v1:0` | [a region, if not `us-east-1`](#bedrock) |
| `mock` | none | | Offline. Runs no agent and gives fixed scores. |

Set `config.model` yourself instead of relying on a default. It keeps your scores tied to one model, and providers retire old model names.

## URLs, endpoints and regions

The agents and the judge read these settings from different places:

- The agents use `config`.
- The judge takes only the key and the model from `config`. It takes everything else from `providers.<name>`.

So when you set `base_url`, `request_path`, `endpoint`, `api_version`, `location`, `project_id` or `allow_insecure_base_url` in the file, write it in **both** places:

```json
{
  "provider": "openai",
  "config": {
    "model": "gpt-4o",
    "base_url": "https://gateway.example.com"
  },
  "providers": {
    "openai": {
      "base_url": "https://gateway.example.com"
    }
  }
}
```

**Warning:** with `base_url` only under `config`, the judge sends its requests, with your gateway key, to the provider's public host. The same happens with base URL variables that are not listed below, such as `ANTHROPIC_BASE_URL`: only the agents read them.

These environment variables reach both the agents and the judge, so they need no repetition: `SKILL_BENCH_OPENAI_BASE_URL`, `SKILL_BENCH_OPENCODE_BASE_URL`, `SKILL_BENCH_OLLAMA_BASE_URL`, `SKILL_BENCH_GEMINI_PROJECT_ID` and `SKILL_BENCH_GEMINI_LOCATION`.

Environment variables win over the file. Some reach only the judge, so unset them or make them match the file:

- `AWS_REGION` and `SKILL_BENCH_BEDROCK_REGION`
- `AZURE_OPENAI_ENDPOINT` and `AZURE_OPENAI_API_VERSION`, with or without the `SKILL_BENCH_` prefix

Rules for a base URL:

- It must be an absolute `http` or `https` URL.
- `http` is allowed only for localhost, unless you set `allow_insecure_base_url` to `true`. The agents do not apply this check to a URL under `providers.ollama`, so never combine a remote `http` URL there with a real key.
- Give the host only. A path such as `/v1` in `base_url` is dropped. To use another path, set `request_path`.

### Azure

`config.model` is your deployment name, not the model name.

```json
{
  "provider": "azure",
  "config": {
    "model": "my-deployment",
    "endpoint": "https://my-resource.openai.azure.com"
  },
  "providers": {
    "azure": {
      "endpoint": "https://my-resource.openai.azure.com"
    }
  }
}
```

Set the key with `SKILL_BENCH_AZURE_API_KEY`. The API version defaults to `2024-02-15-preview`; to change it, set `api_version` in both places. `validate` names missing settings `AZURE_OPENAI_*`, but a run does not read a key from `SKILL_BENCH_AZURE_OPENAI_API_KEY` or `AZURE_OPENAI_API_KEY`.

### Gemini

Requests go to the Vertex AI endpoint, with the key as a Bearer token. The location defaults to `us-central1`.

```bash
export SKILL_BENCH_GEMINI_API_KEY="your-token"
export SKILL_BENCH_GEMINI_PROJECT_ID="my-project"
export SKILL_BENCH_GEMINI_LOCATION="us-central1"
```

Set the location even if you use the default, unless `init --gemini` wrote it to your file.

### Ollama

Ollama has no key, but a run stops if the setting is empty. Use any text:

```json
{
  "provider": "ollama",
  "config": {
    "api_key": "ollama",
    "model": "qwen:7b"
  }
}
```

The server defaults to `http://localhost:11434`. `config.base_url` is ignored. For another port, set `SKILL_BENCH_OLLAMA_BASE_URL`. For another machine over `http`, use the file:

```json
{
  "provider": "ollama",
  "config": {
    "api_key": "ollama",
    "model": "qwen:7b"
  },
  "providers": {
    "ollama": {
      "base_url": "http://192.168.1.5:11434",
      "allow_insecure_base_url": true
    }
  }
}
```

### Groq

The default request goes to `https://api.groq.com/chat/completions`, without Groq's `/openai/v1` prefix. Set the path yourself:

```json
{
  "provider": "groq",
  "config": {
    "model": "llama-3.3-70b-versatile"
  },
  "providers": {
    "groq": {
      "request_path": "/openai/v1/chat/completions"
    }
  }
}
```

`request_path` under `providers` reaches both the agents and the judge, as long as `config` does not set another one.

### OpenCode

OpenCode has no public LLM API. This provider is for your own OpenAI-compatible endpoint, such as LiteLLM or vLLM. Set the model in `config.model` and the rest in the environment:

```bash
export SKILL_BENCH_OPENCODE_API_KEY="your-key"
export SKILL_BENCH_OPENCODE_BASE_URL="https://llm.example.com"
```

### Bedrock

Uses a Bedrock API key and the OpenAI-compatible Runtime path. IAM (SigV4) signing is not supported.

The region defaults to `us-east-1`. For another one, set `location` in both places:

```json
{
  "provider": "bedrock",
  "config": {
    "model": "amazon.nova-lite-v1:0",
    "location": "eu-west-1"
  },
  "providers": {
    "bedrock": {
      "location": "eu-west-1"
    }
  }
}
```

Do not rely on `AWS_BEARER_TOKEN_BEDROCK` for the key; a run does not read it. `AWS_REGION` changes the region for the judge only, so make it match `location` or unset it.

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

1. **It is not on the blocklist.** Shells, `ruby`, `python`, `node`, `curl`, `sudo` and similar names are refused even if you allow them. The full list is `DANGEROUS_COMMANDS` in [`constants.rb`](https://github.com/igmarin/ruby-skill-bench/blob/main/lib/skill_bench/constants.rb).
2. **It is in `allowed_commands`.**
3. **No argument contains a text listed for it in `command_argument_constraints`.** The text can match anywhere in the argument, so `-r` would also refuse `spec/my-rails_spec.rb`.
4. **It has somewhere to run.** With Docker running, that is a [container without network or project gems](docker.md). Without Docker, it is your machine, and only if `allow_host_execution` is `true`.

There is no shell, so pipes, `&&` and `$VARS` do not work.

Both name checks look at the first word only. Allowing `bundle`, `rake`, `find`, `env` or `git` lets the agent run almost anything through them. Leave `allowed_commands` out unless the eval needs a command.

## Finding skills

`--skill` takes a name or a path:

| Value | How it is found |
|---|---|
| `my-service` | Any directory with that name and a `SKILL.md`, at any depth under `skills/` and every `skill_sources` directory. |
| `skills/my-service` | Contains a `/`, so it is a path to the skill directory or its `SKILL.md`. It must be inside the current directory or a `skill_sources` directory. |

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

`skill-bench compare` accepts `pack:<name>` too, but has no `--registry-manifest` option. It also needs that pack's skills directory listed in `skill_sources`.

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

Only top-level `.md`, `.rb`, `.json`, `.yml`, `.yaml` and `.txt` files inside the project are read. A file over 50,000 bytes is skipped without a message. If the total is over 1,000,000 bytes, nothing is inlined. These limits do not apply to `SKILL.md` or `task.md`.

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

A single `run` gains almost nothing, because judge requests are never identical. The cache is in memory only, is not used with `--runs` above 1, and reused replies still count in the reported tokens and cost.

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
- an Ollama setup without the placeholder key
- settings missing from `providers.<name>` for the judge
- criteria without the [five core dimensions](testing-guide.md#2-the-criteria-criteriajson)

It can also report a missing model for `azure`, `gemini` or `ollama` when the file has `"model": null`. Set the model, or remove the key.

## Troubleshooting

**`Configuration error: skill-bench.json not found in the current directory`**
SkillBench reads the file from the directory you run in. Change to that directory, or create the file with `skill-bench init --<provider>`, for example `skill-bench init --openai`. To work offline, use `skill-bench init --mock`.

**`Configuration error: skill-bench.json is not valid JSON`**
Often a missing or extra comma. The warning before the report names the line.

**`Configuration error: skill-bench.json has no "provider"`**
Add one of the names in [Providers](#providers).

**`Configuration error: API key not found for provider '...'`**
Set the variable named in the message, or `config.api_key`. A key under `providers` or in the home file is not used. Ollama needs a [placeholder key](#ollama).

**`Configuration error: Invalid provider name: ...`**
`provider` is misspelled or not supported. See [Providers](#providers).

**`Base URL not set for Opencode`, `AZURE_OPENAI_ENDPOINT not set for Azure` or `GEMINI_PROJECT_ID not set for Gemini`**
After `Baseline agent failed:`, the agents lack the setting. Without that prefix, the judge lacks it. Put it in [both places](#urls-endpoints-and-regions).

**`Insecure provider base_url: refusing to send a credential over cleartext http ...`**
Use `https`, or set `allow_insecure_base_url` to `true` in both places.

**`API Request failed: 429 - ...`**
Rate limit. SkillBench tries a request up to three times for 429 and temporary server errors, then the run fails. Wait, or check your quota. Other 4xx errors are not retried.

**`Network Error: ...`**
The provider could not be reached. Check your connection and the base URL.

**`Error: String does not have #dig method`**
An agent could not start. This message hides the real error. The usual cause is Docker: the daemon answers, but the image does not build or the container does not start. [Build the image yourself](docker.md#building-the-image) to see the real error. Another cause is a symlink in the eval directory that points outside it.

**`Skill path escapes project boundary: ...`**
The skill is outside the current directory. Add its `skills` directory to [`skill_sources`](#skill_sources).

**`Skill not found: ...`**
No directory with that name has a `SKILL.md`. `skill new` writes one only in its default `simple` mode.

**`Multiple skills found with name '...'`**
Pass the path instead of the name.

**`Skill context is empty. Ensure SKILL.md exists and has content.`**
`SKILL.md` is empty, or you used `--pack` without `--skill`.

**`Registry manifest not found: ...`**
Clone agent-mcp-runtime next to your project, or pass `--registry-manifest`.

The next messages go to the agent as the result of its command. They do not stop the run; look for them in the iteration steps of `--format json` output.

| Message | Fix |
|---|---|
| `No allowed commands configured` | Add `allowed_commands` if the eval needs commands. |
| `Command '...' is not permitted` | Add that command to `allowed_commands`. |
| `Command '...' is blocked for security reasons` | It is on the blocklist and cannot be allowed. |
| `Command execution refused: no sandbox isolation is active ...` | Start Docker, or accept the risk of `allow_host_execution`. |
| `Command execution timed out after 30 seconds` | Raise `max_execution_time`. |
