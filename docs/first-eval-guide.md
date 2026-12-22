# Your first eval

This tutorial takes one skill through one eval, from an empty directory to a real score. You need Ruby 3.3 or newer. Steps 1 to 5 are free, and once the gem is installed they work offline. Step 6 needs an API key and costs money.

The example skill teaches a team convention: service objects always return the same kind of hash. A model cannot guess that convention, so the skill has something to add.

## 1. Set up a project

```bash
gem install ruby-skill-bench
mkdir my-first-skill-bench && cd my-first-skill-bench
skill-bench init --mock
```

`init --mock` writes a `skill-bench.json` for the offline mock provider.

## 2. Write the skill

```bash
skill-bench skill new service-result
```

This creates `skills/service-result/SKILL.md` with placeholder text. Replace it:

````bash
cat > skills/service-result/SKILL.md <<'SKILL'
# Skill: service-result

Use this for every Ruby service object.

## Rules

1. Expose one public class method, `.call`, with keyword arguments.
2. On success, return `{ success: true, response: { ... } }`.
3. On invalid input, return `{ success: false, response: { error: { message: "..." } } }`.
4. Never raise an exception for invalid input.

## Example

```ruby
class ArchiveNote
  def self.call(title:)
    return failure('Title is required') if title.to_s.strip.empty?

    { success: true, response: { title: title } }
  end

  def self.failure(message)
    { success: false, response: { error: { message: message } } }
  end
  private_class_method :failure
end
```
SKILL
````

Only the text of `SKILL.md` reaches the agent. Other files in the skill directory do not.

## 3. Write the task

```bash
skill-bench eval new user-registration
```

This creates `task.md` and `criteria.json` in `evals/user-registration/`. Both runs get `task.md` as their prompt. Replace the placeholder:

```bash
cat > evals/user-registration/task.md <<'TASK'
Create a Ruby service object, `UserRegistration`, in `lib/user_registration.rb`.

It takes an email and a password and checks that:

1. the email has an `@` followed by a domain
2. the password has at least 8 characters

The caller must be able to tell success from failure and read the reason for a failure.
On success, give the caller the email.

Add Minitest tests in `test/user_registration_test.rb`.
Use plain Ruby, with no Rails and no database.
You cannot run commands. Write the files and finish.
TASK
```

The task says what to build but does not mention the hash convention. If it did, the run without the skill would follow the convention too, and the eval could not show what the skill adds.

## 4. Write the criteria

`criteria.json` tells the judge what to score. The five dimensions below are required, and their `max_score` values must add up to 100.

```bash
cat > evals/user-registration/criteria.json <<'CRITERIA'
{
  "context": "A plain Ruby service object that validates a registration",
  "dimensions": [
    { "name": "correctness", "max_score": 30 },
    {
      "name": "skill_adherence",
      "max_score": 25,
      "description": "Is there one public .call class method with keyword arguments? Does it return { success: true, response: { ... } } on success and { success: false, response: { error: { message: ... } } } on invalid input, without raising?"
    },
    { "name": "code_quality", "max_score": 20 },
    {
      "name": "test_coverage",
      "max_score": 15,
      "description": "Do the tests cover a valid registration, an invalid email and a password that is too short?"
    },
    { "name": "documentation", "max_score": 10 }
  ],
  "pass_threshold": 70,
  "minimum_delta": 10
}
CRITERIA
```

Look at the `skill_adherence` description. The judge never sees your skill, so the description has to say what to look for in the output.

The [testing guide](testing-guide.md) lists every field.

## 5. Check it offline

```bash
skill-bench validate --criteria evals/user-registration/criteria.json
```

```text
skill-bench validate

[PASS] criteria      evals/user-registration/criteria.json is valid
[PASS] config        skill-bench.json matches the expected shape
[PASS] provider key  mock provider requires no API key

All checks passed.
```

Now run the eval with the mock provider:

```bash
skill-bench run user-registration --skill service-result
```

You should see a score table that ends with this:

```text
  TOTAL                       80/100    80/100      +0

  VERDICT: FAIL (threshold: 70, minimum delta: 10)
```

This FAIL is expected, and the command exits with code 1. The mock provider always gives both runs the same score. What matters here is that a table appears, which means your files load.

## 6. Run it with a real model

Delete the history of the mock runs, switch to a real provider and set its key in your shell. This example uses OpenAI:

```bash
rm -f .skill-bench-trends.json .skill-bench-trends.json.bak
skill-bench init --openai --force
export SKILL_BENCH_OPENAI_API_KEY=your-api-key
skill-bench validate --criteria evals/user-registration/criteria.json
skill-bench run user-registration --skill service-result
```

For Anthropic, use `init --anthropic --force` and `SKILL_BENCH_ANTHROPIC_API_KEY`. Other providers are in [configuration](configuration.md).

Two things to know:

- Keep `api_key` as `null` in `skill-bench.json`, so your key never ends up in Git.
- If Docker is running, the first real run builds a container image. That takes longer and needs network access.

The tool then does this:

1. An agent does the task without the skill. This is the baseline.
2. An agent does the same task with the skill. This is the context run.
3. A judge scores each result in a separate request.
4. The tool compares the scores, prints the verdict and adds the result to `.skill-bench-trends.json`. A run that was cut off at the step limit is not added.

## 7. Read the result

First check that the `Provider:` line names your provider and not `mock`. Then read the table. This one was printed by the real formatter from example scores, so yours will differ:

```text
  DIMENSION                BASELINE   CONTEXT    DELTA
  ──────────────────────── ───────── ───────── ───────
  Correctness (30)                24        27      +3
  Skill Adherence (25)             6        23     +17
  Code Quality (20)               15        17      +2
  Test Coverage (15)               8        10      +2
  Documentation (10)               6         8      +2
  ──────────────────────── ───────── ───────── ───────
  TOTAL                       59/100    85/100     +26

  VERDICT: PASS (threshold: 70, minimum delta: 10)
```

It passes because both conditions hold: context (85) reaches the threshold (70), and the delta (+26) reaches the minimum (10).

Below the table, `WHAT WENT WELL` and `WHAT WENT WRONG` give the judge's reasons for each dimension.

| What you see | What to do next |
|--------------|-----------------|
| Baseline is already high | Make the task depend more on what only the skill explains |
| Delta is negative | Look for rules that conflict with the task or add unneeded work, and remove them |
| `skill_adherence` barely moves | Make the rule in the skill more concrete, or the description easier to check |
| Context score is below the threshold | Read `WHAT WENT WRONG`, then make the task or the skill clearer |
| `Cut off at the step limit` | Raise `max_iterations` in the `config` block of `skill-bench.json` (default 25) |

## 8. Improve the skill

1. Run the eval several times, so you have something to compare with:

   ```bash
   skill-bench run user-registration --skill service-result --runs 3
   ```

   This costs about three times as much as one run. It needs version 2.2.0 or newer.
2. Change one rule in `SKILL.md`.
3. Run the same command again.
4. Compare the mean delta of the two results. If it changed by less than the gap between the lowest and highest delta, you cannot be sure that the change is real.

Type the eval and skill names the same way each time. `user-registration` and `evals/user-registration` are stored as separate histories.

## Next steps

- [Recommended usage](recommended-usage.md): how to design evals that tell you something
- [Testing guide](testing-guide.md): follow-up messages, batch runs and output formats
- [Configuration](configuration.md): providers, allowed commands and error messages
