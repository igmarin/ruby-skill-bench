# Execution

| File | Class | Purpose |
| --- | --- | --- |
| `sandbox.rb` | `Execution::Sandbox` | Copies an eval into a temporary git repository and manages its container |
| `git_dir_files.rb` | `Execution::GitDirFiles` | Lists files the agent left under `.git`, which the diff does not show |
| `sandbox_repository.rb` | `Execution::SandboxRepository` | Runs git on the host: baseline commit and diff |
| `context_hydrator.rb` | `Execution::ContextHydrator` | Inlines files for evals that use `skill_bundle_xml` |
| `source_path_resolver.rb` | `Execution::SourcePathResolver` | Finds the skill directory that matches an eval path |
| `docker/` | | Build context of the sandbox image, described in [docs/docker.md](../../../docs/docker.md) |

```ruby
SkillBench::Execution::Sandbox.run('evals/my-eval') do |sandbox|
  sandbox.path         # temporary directory
  sandbox.container_id # nil without Docker
end
```

This builds the image and starts a container when the Docker daemon responds.
