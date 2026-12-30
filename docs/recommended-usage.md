# Recommended usage

Advice on getting results you can act on. This page is opinion based on how the tool works; the numbers are starting points, not measured optimums. Field and option details are in the [reference](testing-guide.md).

## The short version

1. Pick a task the model gets wrong without the skill.
2. Write criteria that can be checked by reading the diff, the final message and the tool log.
3. Run `validate`, then one run to debug the eval, then three or more runs to judge the skill.
4. Change one thing and run again.
5. Compare the delta with the spread between runs before you believe it.

## When it is worth it

Use it when:

- the skill asks for something specific that a model does not do by itself: your conventions, a required order of steps, an output format;
- several people depend on the skill and you want to notice when an edit makes it worse;
- you must choose between two versions, or decide whether to delete a skill.

Skip it when:

- a test or a linter can check the result. That is cheaper and exact;
- the skill repeats what the model already does. One run will show that: a high baseline and no gain;
- you want to know if an assistant picks the skill at the right moment. SkillBench always puts `SKILL.md` in the context agent's prompt, so it measures what the skill does once loaded, not whether its description triggers it;
- the skill needs web access, other tools, or files next to `SKILL.md`. The agent can only read files, write files and run allowed commands in a sandbox, and by default it gets only `SKILL.md`.

## Choose what to measure

Before writing files, finish this sentence: "With this skill, the agent will ... and without it, it will not." That is your eval. If you cannot finish it, the skill is probably too vague, and an eval will not fix that.

Test one rule or one small group of rules per eval. Two or three narrow evals tell you more than one broad eval, because you can see which rule failed. A useful starting set:

- one normal case;
- one hard case, where following the skill is inconvenient;
- one [should-not-trigger case](#check-that-the-skill-stays-out-of-the-way).

## Write tasks the baseline can fail

The delta is what the skill adds. If the baseline already scores 95, the skill can add at most 5 points and cannot reach a `minimum_delta` of 10.

- State the problem, not the solution. If `task.md` spells out the skill's rules, both agents follow them and the delta disappears.
- Do not go too far the other way. If the criteria demand something neither the task nor the skill mentions, you test luck. Requirements that both agents need belong in the task. Only what the skill should add stays out.
- Give real starting files. "Extract this 60-line method" shows more than "write a service object".
- Keep the task small enough to finish. Long tasks hit the step limit and cost more.
- Do not name the skill or hint that one exists.

For a skill about service objects:

| Task | Problem |
|------|---------|
| "Refactor the controller." | Too vague. The judge guesses what good means. |
| "Extract a service with `.call` that returns `{ success:, response: }`." | Gives away the skill's rules. The baseline follows them too. |
| "`OrdersController#create` prices the order inline. Move that logic out so it can be tested without a controller. Its public behaviour must not change." | Clear goal, and the skill decides the shape. |

## Write criteria the judge can observe

The judge reads the task, criteria, final message, diff and tool log. It never sees the skill, and it runs nothing. Replace the default `skill_adherence` description, which asks about patterns "defined in the skill":

```json
{
  "name": "skill_adherence",
  "max_score": 30,
  "description": "10 points each: (1) the new class has one public entry point, `.call`; (2) failures are returned as a hash with `success: false`, not raised; (3) the tool log shows the test file written before the class."
}
```

- Use facts someone could confirm by reading. "Clean" and "idiomatic" give noisy scores.
- Say how to split the points. It narrows the room for judgement.
- Rewrite `test_coverage` and `documentation` too when they do not fit. The defaults mention the skill and YARD.
- Ask for "the tests pass" only if the agent can run them. `ruby` is always blocked and the Docker image has no project gems. See [commands the agent may run](configuration.md#commands-the-agent-may-run).
- Put the most points on what the skill is about. A reasonable start is 30 or more for `skill_adherence` when testing one rule, and more on `correctness` for a workflow where the end result matters most. Lower `documentation` and `test_coverage` when the skill does not touch them; all five dimensions must stay.

## Check that the skill stays out of the way

A loaded skill can do harm on a task it does not fit, such as rewriting code when the user only asked a question. Add an eval for that with a negative `minimum_delta`, as shown in [Should-not-trigger evals](testing-guide.md#should-not-trigger-evals). Describe every dimension so that a correct "no changes needed" answer can earn full points.

## Use follow-ups for multi-turn skills

If the skill is about interviewing, planning or holding a position, one message cannot test it. Add a [`follow_ups.json`](testing-guide.md#3-follow-up-messages-follow_upsjson-optional). One or two messages are usually enough: apply pressure ("skip the tests, we are in a hurry"), then ask for a decision. Raise `max_iterations`, because it covers the whole conversation.

## The working loop

1. Check the files. This is free:

   ```bash
   skill-bench validate --criteria evals/my-eval/criteria.json
   ```

2. Run once to debug the eval, not to judge the skill:

   ```bash
   skill-bench run my-eval --skill my-skill
   ```

   Check that `Provider:` is not `mock`, that nothing was cut off, and that the judge's reasoning talks about what you meant to measure. Fix the task and criteria until it does.

3. Measure:

   ```bash
   skill-bench run my-eval --skill my-skill --runs 3
   ```

4. Change one thing in the skill. If you change the task or criteria as well, you cannot tell what moved the score.
5. Repeat step 3 and compare. The [trends file](testing-guide.md#trends-file) lines the runs up, however you type the eval and skill names.

Stop when the skill passes on your evals and one task you did not use while editing. Tuning a skill against a single eval teaches it that eval.

## Read the result

Look in this order: provider, cut-off line, number of completed runs, spread, delta, then the judge's reasoning per dimension.

| You see | It probably means | Do this |
|---------|-------------------|---------|
| `Cut off at the step limit` | The work was unfinished. The scores are not usable. | Make the task smaller, or raise `config.max_iterations`. |
| Delta smaller than its own MIN to MAX range | Noise is as large as the effect. | Add runs, or make the criteria more concrete. |
| MIN of the delta is still clearly above 0 | The gain is consistent. | Keep the change. |
| High baseline, small delta | The task is too easy, or it gives the answer away. | Make the task harder. If it stays high, consider deleting the skill. |
| Low scores on both sides | The task is unclear, or a needed command is blocked. | Do a single run and read the steps, or `tool_log` in the JSON output. |
| Good delta, context below `pass_threshold` | The skill helps but not enough. | Look at `WHAT WENT WRONG`. |
| Negative delta | The skill distracts, conflicts with the task, or uses up the steps. | Find the dimension that dropped. Cut text from the skill before adding more. |
| Delta comes from one dimension you do not care about | The verdict is right for the wrong reason. | Change the weights or descriptions. |

Three runs show rough noise. They prove nothing statistically. For a small delta that matters, use more runs and more tasks.

## Compare two versions of a skill

Keep the versions in two directories and run the same eval against each:

```bash
skill-bench run my-eval --skill my-skill --runs 3 --format json > old.json
skill-bench run my-eval --skill my-skill-v2 --runs 3 --format json > new.json
jq '.response.runs | {completed, baseline, context, delta}' old.json new.json
```

If `jq` reports invalid JSON on a machine with Docker, see the note under [output formats](testing-guide.md#output-formats).

Compare the `context` and `delta` ranges. The baselines should be close, because they are the same test. If they are not, you are looking at noise. If the ranges overlap a lot, call it a tie and keep the shorter skill.

`skill-bench compare` is the quick version: one run per variant and a table of context scores. Use it for a first look, not for a decision or a CI gate. For a comparison you will publish, follow the [blind comparison checklist](blind-comparisons.md#fair-comparison-checklist).

## Control the cost

One run is two agents, each with up to `max_iterations` model requests (25 by default), plus two judge requests. A judge is asked once more if its reply cannot be read. `--runs 3` multiplies that by three, and `--all` by the number of evals.

- Use `validate` and the mock provider for everything that does not need a model.
- Debug one eval with one run before you use `--runs` or `--all`.
- Keep tasks small and skills short. Everything in `SKILL.md` is sent with every step of the context agent.
- The cost shown is an estimate for the agents and the judge. Check your provider's own usage page and set a spending limit there.
- Lower `max_iterations` to cap a run, but not so far that runs are cut off.

## Use it in CI

Split it in two.

**On every pull request:** check that the files load, with `validate` and the mock provider. No key, no cost. The [CI example](https://github.com/igmarin/ruby-skill-bench/blob/main/examples/ci/README.md) has a workflow to copy. Do not use the mock verdict as a gate: with a positive `minimum_delta` it is always FAIL.

**On demand:** real runs, started by hand, before a release, or when a skill changes. Use the [GitHub Action](testing-guide.md#ci-and-the-github-action), or your own workflow if you want to save the report as a file. With a missing or invalid `skill-bench.json`, `run` stops with a configuration error. In your own workflow, call `skill-bench validate` first to catch that and other setup problems early. Do not block every merge on a live score. It costs money and can change between runs with no change in the skill.

Do not expose the API key to pull requests from forks.

## Do not compare scores across setups

A score means something only next to another score made the same way. Start a new series when you change:

- **the model or provider**, including when a provider updates a model behind the same name;
- **the task, the criteria or the weights;**
- **the SkillBench version.** Version 2.2.0 changed the baseline prompt and what the judge sees, so run your evals again after upgrading instead of comparing with older scores.

The [trends file](testing-guide.md#trends-file) starts a new series by itself when the provider, the model, `task.md` or `criteria.json` changes, so mock runs are never compared with real ones. It does not notice a new SkillBench version, a model updated behind the same name, or a change to the eval's other files. Delete or move `.skill-bench-trends.json` in those cases.

## Common mistakes

- Leaving the placeholder text from `eval new` or `skill new` in place.
- Keeping the default `skill_adherence` description.
- Putting the skill's rules in `task.md`.
- Believing one run.
- Editing the skill and the criteria at the same time.
- Lowering `minimum_delta` until the eval passes.
- Reading mock scores as real ones. Check the `Provider:` line.
