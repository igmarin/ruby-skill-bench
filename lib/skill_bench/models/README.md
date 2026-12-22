# Models

| File | Class | Purpose |
| --- | --- | --- |
| `config.rb` | `Models::Config` | Reads `./skill-bench.json` |
| `provider.rb` | `Models::Provider` | The provider of a run, with settings merged from the file and the environment |
| `eval.rb` | `Models::Eval` | An eval directory: task, criteria, follow-ups and metadata |
| `follow_ups.rb` | `Models::FollowUps` | Loads the optional `follow_ups.json` |
| `skill.rb` | `Models::Skill` | A skill's name and path |
| `criteria_validator.rb` | `Models::CriteriaValidator` | Checks `criteria.json` for `validate` and `eval generate` |

A run loads its criteria with `SkillBench::Criteria`, whose rules differ from `CriteriaValidator`.
