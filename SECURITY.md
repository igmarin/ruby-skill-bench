# Security Policy

## Supported Versions

| Version | Security fixes |
| ------- | -------------- |
| Latest 2.x release | Yes |
| Older 2.x releases | No. Upgrade to the latest 2.x release |
| < 2.0 | No |

## Reporting a Vulnerability

**Do not open a public issue for a security problem.** Email [ismael.marin@gmail.com](mailto:ismael.marin@gmail.com) with the subject "SECURITY ruby-skill-bench".

Include the steps to reproduce, the gem version, your operating system, whether Docker was running, and the possible impact. Remove API keys first.

A way for a skill, an eval, a model or a project file to run code on your machine, read files outside the sandbox, or get your API key is worth reporting, even though the sandbox is not a security boundary.

## Disclosure Timeline

This project has one maintainer, so these are targets, not guarantees:

- **Acknowledgement:** within 3 business days. If you hear nothing after 7 days, please write again.
- **First assessment:** within 7 business days.
- **Fix and advisory:** within 90 days, with the timing agreed with you.

Fixes are listed in the [changelog](CHANGELOG.md). We credit reporters who want to be named.

## Threat Model

SkillBench gives a language model tools, and lets the task and the skill steer it. Treat skills, evals and any `skill-bench.json` from other people as code you are about to run.

The sandbox limits mistakes. **It is not a security boundary against a hostile skill or eval**, with or without Docker. Run untrusted ones in a disposable virtual machine or CI runner. Give it only a provider key that has a spending limit and that you can revoke, and assume a hostile eval can read that key.

Where each part runs:

| Part | Where it runs |
|---|---|
| The agent's `read_file` and `write_file` tools | On your machine, in a temporary copy of the eval directory |
| The agent's `run_command` tool | In a container when Docker is running. Otherwise it is refused, unless you allow host execution |
| Git, which records what the agent changed | On your machine, over files the agent can change, even when Docker is running |
| Requests to the provider | From your machine |

### What SkillBench does to limit damage

- **Temporary copy.** Agents work on a copy of the eval directory, not on your files. The copy leaves out every `.git` entry, and the `criteria.json`, `follow_ups.json` and `metadata.json` at its root. Any other symlink that points outside the eval directory stops the run.
- **Git.** SkillBench compares the agent's work with a copy of the repository that the agent does not work in. It ignores the repository's own git settings, and yours.
- **File tools.** They reject absolute paths, any path that contains `..`, and symlinks that lead out of the copy.
- **Commands are off by default.** `run_command` accepts only what you list in `allowed_commands`. Commands start without a shell, so `;`, `|` and `$(...)` are plain text.
- **A blocklist on top.** Shells, other interpreters, network tools and system tools are refused even if you list them. `ruby` is the one exception, and it needs Docker: it runs only inside the container, and only when it is in `allowed_commands`. Without Docker it is refused, even with `allow_host_execution`.
- **No silent fallback to your machine.** Without Docker, `run_command` refuses to run until you set `allow_host_execution`.
- **Container settings.** No network, most privileges removed, and your own user ID, which is root if you run SkillBench as root. See [docs/docker.md](docs/docker.md#container-settings).
- **HTTPS for keys.** SkillBench refuses a `base_url` or `endpoint` that uses plain `http` to a host other than localhost, unless you set `allow_insecure_base_url`. See the limits below.
- **Limits.** Each command has a time limit (30 seconds by default), which covers the command and the wait for its output. Each agent has a step limit (25 by default).

### What it does not protect against

- **A hostile `skill-bench.json`.** The file in the current directory decides where your API key is sent and which commands may run. Read it before you run SkillBench in a repository you did not write.
- **Allowed commands that run other commands.** The checks look at the first word only. Allowing `rake`, `rspec`, `bundle`, `make`, `find`, `env` or `git` in effect gives the agent a shell. So does allowing `ruby`, inside the container: a Ruby script can start any program there, including blocked ones. The blocklist matches exact names, so an allowed `/bin/sh` is not blocked. `command_argument_constraints` makes misuse harder but does not prevent it.
- **Commands on your machine.** With `allow_host_execution` and no Docker, commands run as your user. They can read your files, use the network, and see your environment variables, including API keys.
- **Every way to send a key over plain `http`.** The check does not cover a full URL in `request_path`. Use `https` there.
- **Heavy use of resources.** Containers have no memory, CPU or process limits. The time limit does not stop:
  - on your machine, a process started by the command that moves to its own process group or session;
  - on your machine, a background process that does not hold the output open, when its command ends in time;
  - in a container, a background process whose command has ended. It can run until the container stops, at the end of that agent's run.
- **Background processes.** An allowed command that keeps running can get past the symlink check of the file tools.
- **Data sent to the provider.** The task, the skill, the scoring criteria, the files the agent reads or changes, and the output of its commands go to the provider you configured. Do not put secrets in an eval.
- **Eval and skill paths.** `run` accepts any path as the eval directory. Skill paths must be inside your project or `skill_sources`, but symlinks in them are followed, and `--pack` reads other directories. A skill can therefore send a file from elsewhere on your machine to the provider.
- **Scores.** A hostile skill or agent can try to influence the judge. Do not use the score as the only check before a merge.

## Using SkillBench Safely

1. Keep API keys in environment variables. If you put one in `skill-bench.json`, add that file to `.gitignore`.
2. Use a separate key with a spending limit.
3. With a gateway, set its URL under `config`, so that the agents and the judge both use it. See [URLs, endpoints and regions](docs/configuration.md#urls-endpoints-and-regions).
4. Leave `allowed_commands` out unless an eval needs a command. Never add commands for skills you do not trust.
5. In a repository you did not write, read the skill, the eval and `skill-bench.json` before you run anything. Look for hidden files and symlinks too: `find . -type l` and `find . -iname .git`.
6. Check reports and logs before you share them. They can contain file contents, command output and provider error messages, and a badly formed key can appear in an error.
7. Revoke the key if you think you ran something hostile.

Settings are described in [docs/configuration.md](docs/configuration.md#commands-the-agent-may-run).
