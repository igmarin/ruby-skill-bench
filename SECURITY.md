# Security Policy

## Supported Versions

| Version | Security fixes |
| ------- | -------------- |
| 2.x     | Yes            |
| < 2.0   | No             |

## Reporting a Vulnerability

**Do not open a public issue for a security problem.** Report it in one of these ways:

1. **GitHub private vulnerability reporting (preferred):** open the
   [Security tab](https://github.com/igmarin/ruby-skill-bench/security) and
   click **"Report a vulnerability"**.
2. **Email:** [ismael.marin@gmail.com](mailto:ismael.marin@gmail.com).

Include steps to reproduce, the affected versions and the possible impact.

## Disclosure Timeline

- **Acknowledgement:** within 3 business days of your report.
- **First assessment:** within 7 business days.
- **Fix and coordinated disclosure:** we aim to release a fix and publish an
  advisory within 90 days, and agree on the timing with you.

We credit reporters who want to be named.

## Threat Model

SkillBench gives a language model tools, and lets the task and the skill steer it. Treat skills and evals from other people as code you are about to run.

The sandbox limits mistakes. **It is not a security boundary against a hostile skill or eval**, with or without Docker. Run untrusted ones in a disposable virtual machine or CI runner that holds no other secrets.

Where each part runs:

| Part | Where it runs |
|---|---|
| The agent's `read_file` and `write_file` tools | On your machine, in a temporary copy of the eval directory |
| The agent's `run_command` tool | In a container when Docker is running. Otherwise it is refused, unless you allow host execution |

### What SkillBench does to limit damage

- **Temporary copy.** Agents work on a copy of the eval directory, not on your files. The copy leaves out every `.git` entry, and the `criteria.json`, `follow_ups.json` and `metadata.json` at its root. A symlink that points outside the eval directory stops the run.
- **File tools.** They reject absolute paths, any path that contains `..`, and symlinks that lead out of it.
- **Commands are off by default.** `run_command` accepts only what you list in `allowed_commands`. Commands start without a shell, so `;`, `|` and `$(...)` are plain text.
- **No silent fallback to your machine.** Without Docker, `run_command` refuses to run until you set `allow_host_execution`.
- **Container settings.** No network, no extra privileges, your own user ID. See [docs/docker.md](docs/docker.md#container-settings).
- **HTTPS for keys.** SkillBench does not send a key over plain `http` to a host other than localhost, unless you set `allow_insecure_base_url`. One exception: for Ollama, the agents do not check a URL set under `providers.ollama`. If that URL is remote, use `https`, or do not set a real key.
- **Limits.** Each command has a time limit (30 seconds by default) and each agent a step limit (25 by default).

### What it does not protect against

- **Allowed commands that run other commands.** The checks look at the first word only. Allowing `rake`, `rspec`, `bundle`, `make`, `find`, `env` or `git` in effect gives the agent a shell. The blocklist matches exact names, so an allowed `/bin/sh` is not blocked. `command_argument_constraints` makes misuse harder but does not prevent it.
- **Commands on your machine.** With `allow_host_execution` and no Docker, commands run as your user. They can read your files, use the network, and see your environment variables, including API keys.
- **Heavy use of resources.** Containers have no memory, CPU or process limits.
- **Data sent to the provider.** The task, the skill, the files the agent reads and the output of its commands go to the provider you configured. Do not put secrets in an eval.
- **Eval paths.** `run` accepts any path as the eval directory. Only skill paths are limited to your project and `skill_sources`.

## Using SkillBench Safely

1. Keep API keys in environment variables. If you put one in `skill-bench.json`, add that file to `.gitignore`.
2. Use a separate key with a spending limit.
3. With a gateway, set its URL for the judge as well. Otherwise the judge sends your key to the provider's public host. See [URLs, endpoints and regions](docs/configuration.md#urls-endpoints-and-regions).
4. Leave `allowed_commands` out unless an eval needs a command. Never add commands for skills you do not trust.
5. Read a skill and its eval before you run them.
6. Check reports before you share them. They can contain file contents, command output and provider error messages.

Settings are described in [docs/configuration.md](docs/configuration.md#commands-the-agent-may-run).
