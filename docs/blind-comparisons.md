# Blind comparisons

How the judge is kept blind, where that can break, and how to report a fair comparison between skill versions.

## What the judge does not know

- Each run is scored in its own request. The judge never sees two outputs together, so there is no order effect between them.
- Both requests contain the same task and criteria. The skill text goes only to the agent that uses it, never to the judge.
- Skill names, and failed attempts to open the skill's own files, are removed from the tool log and from `.git` paths. No mark is left, because a mark would appear in one run only.

The full judge prompt is described in [What the Judge Sees](testing-guide.md#4-what-the-judge-sees).

## What can still give it away

- The agent's own message and file contents are not rewritten. A skill that tells the agent to announce itself ("Using skill X") reveals the run. Avoid such lines, or expect a biased score.
- A name with a hyphen or underscore stays if `task.md` or a follow-up mentions it, because both runs know it.
- A single-word name is removed only from `skills/<name>` and `.git/<name>/` paths. Elsewhere it could be an ordinary word.
- Criteria that name the skill tell the judge what to look for. Write them as [observable requirements](recommended-usage.md#write-criteria-the-judge-can-observe).

## Fair comparison checklist

Every `run` includes its own baseline without the skill. To compare "no skill", "current skill" and "new skill", run the same eval once with each version.

1. Write the task and criteria before you look at any output.
2. Keep everything else the same: task, starting files, criteria, model, `skill-bench.json`, gem version and number of runs.
3. Keep some tasks aside that you never use while editing the skill. Test on them at the end.
4. Save the JSON report of each run. It holds scores, reasoning, steps, tokens and failed runs. It does not hold the agent's files, which are deleted with the sandbox.
5. Record next to it what the report does not contain: the commit of the skill and the eval, the model and the gem version.
6. Report every run, including failed and cut-off ones.

A judge's score is an opinion about text. If the change must work, apply it to a real project and run the tests yourself. A failing test outweighs a good score. A few runs with a small difference show nothing either way; say so in the report.
