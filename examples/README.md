# Examples

These examples use the built-in `mock` provider, so they need no API key and no network. The gem does not include them. Clone the repository and run `bundle install` first.

The mock provider gives both runs 80/100. With the usual `minimum_delta` of 10, every mock run ends in `VERDICT: FAIL` with exit code 1. That is the expected result here. It shows that the eval loads and the report works, not that the skill is bad.

## `offline-quickstart/`

A complete eval: a config, a task, criteria and a skill.

```bash
cd examples/offline-quickstart
bundle exec skill-bench run evals/improve-greeting --skill skills/greeting-skill
```

The run is recorded in `.skill-bench-trends.json` in that directory. You can delete the file. `./run.sh` runs the same command, then prints the exit code and the recorded file.

To test a real model, replace the config with `bundle exec skill-bench init --<provider> --force` and set your key. See [configuration](../docs/configuration.md). Do not copy this eval as a model for your own: its task already states most of the skill's rules, so the run without the skill can follow them too. The [first eval guide](../docs/first-eval-guide.md) shows a better one.

## `api/generate_scaffold.rb`

Creates an eval and a skill from templates, runs the eval from Ruby code and prints the verdict. Run it from the repository root:

```bash
bundle exec ruby examples/api/generate_scaffold.rb
```

The generated files go to `examples/api/out/`, which Git ignores.

## `template_registry_demo.rb`

Prints the eval templates that `TemplateRegistry` can produce. It does not run an eval and writes no files.

```bash
bundle exec ruby examples/template_registry_demo.rb
```

## `ci/`

A GitHub Actions workflow to copy into your own repository. Read [ci/README.md](ci/README.md) first, because the template needs a real provider and an API key.
