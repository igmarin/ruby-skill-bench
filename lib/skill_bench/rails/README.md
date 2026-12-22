# Rails templates

`skill_templates.rb` holds the Ruby files that `skill-bench skill new <name> --mode rails` writes:

| `--template` | File |
| --- | --- |
| `service_object` (default) | `service.rb` |
| `concern` | `concern.rb` |
| `active_record_model` | `model.rb` |

It also writes a `SKILL.md`. Only that file reaches the agent in `skill-bench run`.
