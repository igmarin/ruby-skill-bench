# Rails templates

`skill_templates.rb` holds the Ruby files that `skill-bench skill new <name> --mode rails` writes:

| `--template` | File |
| --- | --- |
| `service_object` (default) | `service.rb` |
| `concern` | `concern.rb` |
| `active_record_model` | `model.rb` |

This mode does not write a `SKILL.md`. Add one before you use the skill with `skill-bench run`.
