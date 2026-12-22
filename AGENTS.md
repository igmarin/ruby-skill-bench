# Agent instructions

## Docs to trust

- Commands and overview: `README.md`
- `skill-bench.json`, providers and environment variables: `docs/configuration.md`
- Eval files, scoring and output: `docs/testing-guide.md`
- How to design useful evals: `docs/recommended-usage.md`
- How a run works, and the fail-closed host execution rule: `docs/architecture.md`
- Sandbox image: `docs/docker.md`
- Threat model: `SECURITY.md`
- Checks, tests, adding a provider or a command: `CONTRIBUTING.md`
- Next product work: `ROADMAP.md`
- `plans/` is historical. Do not treat those files as open work.

If a doc and the code disagree, trust the code and fix the doc.

## How to change this repo

1. New behavior: write a failing Minitest under `test/`, run that file, then write the minimum code to pass.
2. One file: `bundle exec ruby -Itest test/<path>_test.rb`
3. Before a pull request, run what CI runs:
   - `bundle exec rake test`
   - `bundle exec rubocop`
   - `bundle exec rake reek`
   - `bundle exec rake yard:coverage`
   - `bundle exec bundle-audit check --update`
4. Every `.rb` file starts with `# frozen_string_literal: true`.
5. Service objects expose `.call`. Those that can fail return `{ success:, response: }`.
6. Try the CLI with `skill-bench init --mock`. Other providers make paid API calls.
7. Do not commit `repomix-output.*` or `coverage/`.

## Code intelligence

The first two are not in the repository. Use them if they exist locally.

1. `.codegraph/`: run `codegraph explore "<symbol or question>"` or use the CodeGraph MCP tools.
2. `graphify-out/graph.json`: use `graphify explain`, `graphify path` or the Graphify MCP.
3. For a pack of the whole repository, run `repomix`. It reads `repomix.config.json`.
4. Regenerate Graphify with `graphify extract . --backend deepseek --no-cluster`.
