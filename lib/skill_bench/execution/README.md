# Execution Environment

Provides isolated execution environments for agent evaluation.

## Components

| File | Class | Purpose |
|------|-------|---------|
| `context_hydrator.rb` | `Execution::ContextHydrator` | Loads source context and wraps in XML tags |
| `git_dir_files.rb` | `Execution::GitDirFiles` | Reports files the agent left under `.git` |
| `sandbox_repository.rb` | `Execution::SandboxRepository` | Runs git on the host: baseline commit and diff |
| `sandbox.rb` | `Execution::Sandbox` | Creates isolated tempdir with git init |
| `source_path_resolver.rb` | `Execution::SourcePathResolver` | Resolves skill paths from eval names |

## Usage

```ruby
sandbox = SkillBench::Execution::Sandbox.new(source_path:).prepare
```
