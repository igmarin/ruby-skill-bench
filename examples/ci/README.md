# CI example

Use two kinds of CI job:

- **On every pull request:** check that the evals load. This is free and needs no key.
- **On demand:** run the evals with a real model. This costs money and the score decides the result.

Do not use the mock provider's verdict as a gate. It gives both runs the same score, so it fails any eval that asks for an improvement.

## Check evals on every pull request

Copy this to `.github/workflows/skill-bench-check.yml`. It assumes `evals/` is in the repository root. Replace `my-service` with your skill. The commands were tested locally, not on GitHub.

```yaml
name: skill-bench-check
on: [pull_request]

jobs:
  check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: ruby/setup-ruby@v1
        with:
          ruby-version: "3.3"
      - run: gem install ruby-skill-bench
      - name: Check that every eval loads
        run: |
          skill-bench init --mock --force
          count=0
          while IFS= read -r -d '' task; do
            count=$((count + 1))
            dir=$(dirname "$task")
            echo "Checking $dir"
            test -f "$dir/criteria.json"
            skill-bench validate --criteria "$dir/criteria.json"
            skill-bench run "$dir" --skill my-service --format json > result.json || true
            jq -e .success result.json
          done < <(find evals -name task.md -print0)
          test "$count" -gt 0
```

The job fails when there are no evals, or when an eval or the skill cannot be loaded. It ignores the mock verdict: `success` in the JSON means "ran and was scored", not PASS. Both commands are needed, because `validate` does not notice a missing core dimension or an empty `SKILL.md`.

`init --mock --force` replaces the config in the CI checkout. Do not run it on your own copy. This job therefore does not check your real `skill-bench.json`.

## Run evals with a real model

Copy `github-action.yml` from this directory to `.github/workflows/skill-bench.yml`. It starts by hand, writes `junit.xml` and uploads it as an artifact. The job fails when the eval fails.

1. Commit a `skill-bench.json` for your provider, with `api_key` set to `null`.
2. Add the API key as a repository secret. The template uses `SKILL_BENCH_OPENAI_API_KEY`; change the name in both steps for another provider.
3. Replace `my-first-eval` and `my-service` with your eval and skill.

The template was not tested on GitHub with a real key. Its comments explain why it validates the config and builds the sandbox image before the run.

This repository also has a reusable action that runs a whole directory of evals. The [testing guide](../../docs/testing-guide.md#ci-and-the-github-action) describes it.

Both the template and the action install the newest published gem. To stay on one version, use `gem install ruby-skill-bench -v <version>` in the template, or the `version` input of the action (v2.2.1 or newer).
