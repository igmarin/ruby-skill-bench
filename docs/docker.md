# Docker sandbox

When Docker is running, SkillBench runs the agent's commands in a container. You do not need to set anything up: the first run with a real provider builds the image, which needs network access and takes longer. The mock provider does not use Docker.

Only commands the agent runs through `run_command` go to the container. The agent's file tools run on your machine, on the same temporary directory, and so does the git command that records the changes. See the [threat model](https://github.com/igmarin/ruby-skill-bench/blob/main/SECURITY.md#threat-model).

## What happens in each case

| Docker state | Result |
|---|---|
| Running, image present | Commands run in the container. |
| Running, image missing | The image is built first. |
| Running, but the build or the start fails | The run fails. It does not fall back to your machine. |
| Not installed, or the daemon is stopped | Commands are refused, unless [`allow_host_execution`](configuration.md#commands-the-agent-may-run) is `true`. |

A container starts for each agent, even if you allow no commands.

Each command starts through `timeout` inside the container, with the value of [`max_execution_time`](configuration.md#keys-in-skill-benchjson), so a command that runs too long is stopped there too. A background process left by a command that has ended runs until the container stops.

## What is in the image

| Item | Value |
|---|---|
| Base | `ruby:3.4-bookworm` |
| Added | `git` |
| Working directory | `/sandbox`, the temporary copy of your eval directory |

The image has no RSpec and none of your project's gems. Containers start with `--network none`, so `bundle install` cannot download anything during a run. To run tests in the container, include everything they need in the eval directory, built for Linux.

`ruby` runs only in this container, and only when it is in [`allowed_commands`](configuration.md#commands-the-agent-may-run). Without Docker it is refused, even with `allow_host_execution`. Other commands on the blocklist, such as `bash`, are refused here too, even though the image has them.

## Building the image

You need this only to see a build error, or to have the image ready before a run. An automatic build prints to stderr, so it does not change the output of `--format json` or `--format junit`.

With the gem installed:

```bash
image="$(ruby -e 'require "skill_bench"; puts SkillBench::Constants::Sandbox.image_ref')"
context="$(ruby -e 'require "skill_bench"; puts SkillBench::Constants::Sandbox.docker_context_path')"
docker build -t "$image" "$context"
```

In a clone of this repository:

```bash
bundle exec rake docker:build
```

The image is named `evaluator-sandbox:<gem version>`, so upgrading the gem builds a new one. You cannot choose another image or Dockerfile for one eval. Old images stay on disk until you remove them. Build on the machine that runs the evals: an image built on Apple Silicon does not match an amd64 CI runner.

## Container settings

| Flag | Effect |
|---|---|
| `--user <uid>:<gid>` | Runs as your user. This is root only if you run SkillBench as root. |
| `--security-opt no-new-privileges` | Prevents gaining privileges. |
| `--cap-drop ALL`, `--cap-add CHOWN`, `--cap-add DAC_OVERRIDE` | Keeps only two capabilities. |
| `--network none` | No network. |
| `-v <temporary directory>:/sandbox:rw` | The only host directory it can see. |
| `--rm` | The container is deleted when it stops. |

Not set: limits on memory, CPU or processes, and a read-only root filesystem.
