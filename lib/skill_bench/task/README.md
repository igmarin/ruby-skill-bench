# Task

| File | Class | Purpose |
| --- | --- | --- |
| `directory_finder.rb` | `Task::DirectoryFinder` | Finds eval directories for `--all` and `--evals-dir` |
| `evaluator.rb` | `Task::Evaluator` | Deprecated, and it no longer works with the current judge |
| `file_reader.rb` | `Task::FileReader` | Used only by `Task::Evaluator` |

```ruby
require 'pathname'
require 'skill_bench'

SkillBench::Task::DirectoryFinder.call(Pathname.new('evals'))
```

If `evals/task.md` exists, the result is `evals` alone. Otherwise it is every nested directory that has a `task.md`, sorted by path.
