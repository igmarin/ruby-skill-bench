# Contributing to Ruby Skill Bench

## Set up

You need Ruby 3.3 or newer, Bundler and Git. Docker is optional.

```bash
git clone https://github.com/igmarin/ruby-skill-bench.git
cd ruby-skill-bench
bundle install
bundle exec rake test
```

Read [docs/architecture.md](docs/architecture.md) before changing how a run works. Planned work is in [ROADMAP.md](ROADMAP.md).

## Make a change

1. Fork the repository and create a branch: `git checkout -b fix/short-name`.
2. Write a failing test under `test/`, then the smallest change that passes it. Cover the failure path too.
3. Run the checks below.
4. Update the docs and `CHANGELOG.md` when behavior changes.
5. Commit with a `type: subject` message, for example `fix: reject empty tasks`.
6. Open a pull request. Say what changed and why, and link the issue.

## Checks

CI runs all of these on every supported Ruby version:

```bash
bundle exec rake test
bundle exec rubocop
bundle exec rake reek
bundle exec rake yard:coverage
bundle exec bundle-audit check --update
```

`bundle exec rake` runs RuboCop, Reek and the tests, but not the other two. Use `rake reek`, not plain `reek`, which reads stdin when it is not in a terminal.

## Tests

The suite uses Minitest, Mocha and WebMock. It makes no real HTTP requests. Coverage is written to `coverage/` on every run.

```bash
# One file
bundle exec ruby -Itest test/dimension_test.rb

# Live Docker tests. Build first: they reuse an existing image of the same version.
bundle exec rake docker:build
SKILL_BENCH_DOCKER_TESTS=1 bundle exec ruby -Itest test/evaluator/sandbox_docker_live_test.rb
```

| Directory | Covers |
| --- | --- |
| `test/cli/` | CLI commands |
| `test/agent_eval/` | `Commands::*`, run services, Rails templates |
| `test/services/` | Formatters, cost, cache, skill resolution, templates |
| `test/evaluator/` | Provider clients, config, sandbox, agent loop, `run_command` |
| `test/judge/` | Judge replies and variance |
| `test/models/` | Eval, skill, criteria and follow-up models |
| `test/registry/` | Pack resolution |
| `test/tools/` | File tools |
| `test/agent/`, `test/history_recorder/` | Agent helpers and the old history recorder |
| `test/evals/` | Fixtures of the bundled evals |

The remaining tests are directly under `test/`.

- A test that writes files works in a temporary directory and restores the original one in `teardown`.
- `test/test_helper.rb` removes provider variables from the environment. A test that sets one must restore it.
- `WebMock::NetConnectNotAllowedError` means a request has no stub. Add or fix the stub.
- "E2E sibling repositories not present" is a normal skip. Those tests need `agent-mcp-runtime` and the four pack repositories in its `registry.json` cloned next to this repository. Two of them fail when `rails-agent-skills` or `ruby-core-skills` has no `tile.json`.

## Code style

RuboCop, Reek and the YARD check enforce most rules. See `.rubocop.yml` and `.reek.yml` for the limits. In addition:

- Start every Ruby file with `# frozen_string_literal: true`.
- Give service objects a `.call` class method.
- When a service can fail, return `{ success:, response: }`, with the reason at `response[:error][:message]`. Services that cannot fail may return a plain value.
- Document public and protected methods with YARD, including `@param`, `@return` and `@raise`.
- Log errors with `SkillBench::ErrorLogger.log_error`.
- Use `Clients::ResponseBuilder` for provider errors and `Services::ErrorResponseBuilder` for run errors.

## Add a provider

Copy `lib/skill_bench/clients/providers/xai.rb` for an API that is compatible with OpenAI. This example adds `my_ai`:

1. Create `lib/skill_bench/clients/providers/my_ai.rb`. Subclass `BaseClient`, register the class with `ProviderRegistry.register(:my_ai, self)`, and define `provider_name`, `base_url` and `request_path`. Put the API version in `request_path`, because its leading `/` drops any path in `base_url`.
2. If the API differs from OpenAI's, also override `request_headers`, `request_body`, `extract_message`, `extract_usage` or `missing_config_keys`.
3. Require the file in `lib/skill_bench/clients/all.rb`.
4. Add the settings and default model to `lib/skill_bench/clients/provider_schemas.rb`. This adds `init --my_ai`, the help entry and the name that `validate` accepts.
5. Add the class to the `InstanceVariableAssumption` exclusions in `.reek.yml`.
6. Add tests in `test/evaluator/clients/providers/`, and the provider name to the list in `test/test_helper.rb`.
7. Add the provider to [docs/configuration.md](docs/configuration.md).

`SKILL_BENCH_MY_AI_API_KEY` and `SKILL_BENCH_MY_AI_MODEL` then work without more code. If users must set a `base_url`, `endpoint`, `location`, `project_id` or `api_version` through the environment, also map those variables in `lib/skill_bench/config/env_overrides.rb`, with the same `SKILL_BENCH_<PROVIDER>_<SETTING>` names. Without that mapping the agent sees them but the judge does not. A default other than the model, such as `location`, must also be in `lib/skill_bench/config/defaults.rb` for the judge to use it.

Cost shows as `—` until the model has a price in `lib/skill_bench/services/cost_calculator.rb`.

## Add a command

`lib/skill_bench/cli/init_command.rb` and `lib/skill_bench/commands/init.rb` are a small pair to copy. This example adds `skill-bench my`:

1. Create `lib/skill_bench/cli/my_command.rb` with `Cli::MyCommand.call(argv)`. It parses options, returns an integer exit code and never calls `exit`.
2. Require it in `lib/skill_bench/cli.rb` and add `when 'my'` to `CLI#call`.
3. If the command writes files or needs its own logic, put that in `lib/skill_bench/commands/my_command.rb` and require it in `lib/skill_bench.rb`. Use the same keyword names in both classes.
4. Add the command to `lib/skill_bench/cli/help_printer.rb`.
5. Add tests in `test/cli/`, and in `test/agent_eval/commands/` for step 3.
6. Add the command to the README.

Make private class methods with `private_class_method`. A plain `private` has no effect on `def self.`. RuboCop still requires a comment on them.

## Releases

Maintainers release the gem:

1. Update `lib/skill_bench/version.rb` and `CHANGELOG.md`.
2. Run `bundle exec rake package:verify` to build the gem and check its files.
3. Tag the release and publish the gem.
4. Change `igmarin/ruby-skill-bench@v...` to the new tag in both GitHub Action examples: [docs/testing-guide.md](docs/testing-guide.md#ci-and-the-github-action) and the header of `action.yml`.

## Report a problem

Use the [issue templates](https://github.com/igmarin/ruby-skill-bench/issues/new/choose). Remove API keys from anything you paste.

Do not open a public issue for a security problem. Follow [SECURITY.md](SECURITY.md).

## Conduct

This project follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

Contributions are licensed under the [MIT License](LICENSE).
