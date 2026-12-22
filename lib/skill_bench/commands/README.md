# Commands

What the CLI does after parsing options. Each class has one `.run` method. `compare`, `validate` and `eval generate` have no class here.

| File | Call | Result |
| --- | --- | --- |
| `init.rb` | `Init.run(provider:, force: false)` | Writes `skill-bench.json`. Raises if it exists, unless `force` is true |
| `run.rb` | `Run.run(eval_name:, skill_names:, pack: nil, registry_manifest: nil, runs: 1)` | Runs an eval through `Services::RepeatRunnerService` |
| `skill_new.rb` | `SkillNew.run(name:, mode: 'simple', template: 'service_object', force: false)` | Writes `SKILL.md` under `skills/<name>/`, plus a Ruby file for `advanced` and `rails` |
| `eval_new.rb` | `EvalNew.run(name:, runtime: 'ruby', force: false)` | Writes `task.md` and `criteria.json` under `evals/<name>/`, plus `rails_helper.rb` for `rails` |

`SkillNew` and `EvalNew` raise if a file they would write exists, unless `force` is true.

Tests are in `test/agent_eval/commands/`. They call the class inside a temporary directory:

```ruby
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    SkillBench::Commands::Init.run(provider: :mock)

    assert_path_exists 'skill-bench.json'
  end
end
```
