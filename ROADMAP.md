# Roadmap

Open product work. Shipped changes are in [CHANGELOG.md](CHANGELOG.md). Old design notes are in [`plans/`](plans/README.md).

## 1. Starting code for the bundled evals

Most evals under `evals/skills/*/basic/` have only `task.md` and `criteria.json`, so the agent has no code to work on. That makes it hard to measure whether a skill helps.

These already have starting code, tests and a matching skill in `skills/`: `create-service-object`, `refactor-process`, `triage-bug` and `write-yard-docs`. For the others the skill is not in this repository.

Next: add starting code to more of them, a few at a time, with a fixture test in `test/evals/`. Do not add providers in the same change.

## 2. IAM authentication for Bedrock

The Bedrock provider accepts only a Bedrock API key. IAM SigV4 signing is not supported yet.
