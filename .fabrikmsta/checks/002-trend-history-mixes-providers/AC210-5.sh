#!/usr/bin/env bash
# AC210-5: an entry of 2.2.2 is kept unchanged, not compared, and causes no warning
# Drives the real CLI in a throwaway project. No network: at most a stub model server on 127.0.0.1.
set -uo pipefail
ROOT=$(pwd -P)
[ -f "$ROOT/bin/skill-bench" ] || { echo "Run this from the worktree root"; exit 2; }
export BUNDLE_GEMFILE="$ROOT/Gemfile"
WORK=$(cd "$(mktemp -d)" && pwd -P)
STUB_PID=
trap '[ -n "$STUB_PID" ] && kill "$STUB_PID" 2>/dev/null; rm -rf "$WORK"' EXIT
FAILED=0
ok()  { echo "ok    $1"; }
bad() { echo "FAIL  $1"; FAILED=1; }
check() { local label=$1; shift; if "$@"; then ok "$label"; else bad "$label"; fi; }
finish() { [ "$FAILED" = 0 ] && echo "RESULT AC210-5: pass" || echo "RESULT AC210-5: FAIL"; exit "$FAILED"; }

# Settings from the developer's shell or home must not reach the runs; no Docker, so nothing starts a container.
for name in $(env | cut -d= -f1 | grep -E '^(SKILL_BENCH|OPENAI|OLLAMA)_'); do unset "$name"; done
mkdir -p "$WORK/home" "$WORK/project"
export DOCKER_HOST="unix://$WORK/no-docker.sock"
HISTORY=.skill-bench-trends.json
sb() { HOME="$WORK/home" bundle exec "$ROOT/bin/skill-bench" "$@"; }

# Runs `skill-bench run ...` into $WORK/out and $WORK/err. Exit 1 only means the verdict was FAIL,
# so a run counts as scored when it added an entry to the history.
entries() { ruby -rjson -e 'puts(File.file?(ARGV[0]) ? JSON.parse(File.read(ARGV[0])).size : 0)' "$HISTORY"; }
run() {
  local before after
  before=$(entries)
  sb run "$@" >"$WORK/out" 2>"$WORK/err"
  after=$(entries)
  echo "\$ skill-bench run $*   [history $before -> $after]  $(grep -E '^ *TREND' "$WORK/out" | sed 's/^ *//')"
  if [ "$after" -ne $((before + 1)) ]; then
    bad "the run was not scored and recorded"; tail -5 "$WORK/out" "$WORK/err"
  fi
}
has_trend() { grep -qE '^ *TREND' "$WORK/out"; }
no_trend()  { grep -q 'VERDICT:' "$WORK/out" && ! has_trend; }
# Evaluates Ruby with h = history entries and j = JSON printed by the last run (or nil).
holds() {
  ruby -rjson -e 'h = JSON.parse(File.read(ARGV[0])); j = (JSON.parse(File.read(ARGV[1])) rescue nil)
    exit(eval(ARGV[2]) ? 0 : 1)' "$HISTORY" "$WORK/out" "$1"
}
show() { ruby -rjson -e 'h = JSON.parse(File.read(ARGV[0])); j = (JSON.parse(File.read(ARGV[1])) rescue nil)
  puts "      #{eval(ARGV[2])}"' "$HISTORY" "$WORK/out" "$1"; }

cd "$WORK/project" || exit 2
{ sb init --mock && sb eval new e1 && sb skill new s1; } >"$WORK/setup" 2>&1 || { cat "$WORK/setup"; exit 2; }

# Written by the v2.2.2 CLI for this eval and skill; only the totals are changed, so that a comparison would show.
cat >"$WORK/old.json" <<'JSON'
[
  {
    "timestamp": "2026-12-30T15:10:20-06:00",
    "eval_name": "evals/e1",
    "skill_names": [
      "skills/s1"
    ],
    "verdict": false,
    "baseline_total": 50,
    "context_total": 50,
    "deltas": {
      "correctness": 0,
      "skill_adherence": 0,
      "code_quality": 0,
      "test_coverage": 0,
      "documentation": 0
    }
  }
]
JSON
cp "$WORK/old.json" "$HISTORY"
export OLD="$WORK/old.json"
kept='JSON.generate(h.first) == JSON.generate(JSON.parse(File.read(ENV["OLD"])).first)'
quiet() { [ ! -s "$WORK/err" ] && ! grep -qiE 'warn|error' "$WORK/out"; }

run evals/e1 --skill skills/s1
check "no TREND from the 2.2.2 entry" no_trend
check "no warning or error" quiet
[ -s "$WORK/err" ] && head -5 "$WORK/err"
check "the 2.2.2 entry is unchanged" holds "$kept"
run evals/e1 --skill skills/s1 --format json
check "the next run is compared with the new entry only" holds 'j.dig("response", "trend", "context_delta").zero? && j.dig("response", "trend", "judge_variance", "n") == 2'
check "no warning or error" test ! -s "$WORK/err"
check "the 2.2.2 entry is still unchanged" holds "$kept"

# The ticket's own step to verify, one process per file, side by side.
cd "$ROOT" || exit 2
PIDS=() FILES=(test/trend_tracker_test.rb test/agent_eval/services/trend_recorder_service_test.rb)
for i in "${!FILES[@]}"; do
  bundle exec ruby -Itest "${FILES[$i]}" >"$WORK/test$i" 2>&1 &
  PIDS+=($!)
done
for i in "${!FILES[@]}"; do
  if wait "${PIDS[$i]}"; then ok "${FILES[$i]}"; else bad "${FILES[$i]}"; grep -A8 -E '^ *[0-9]+\) ' "$WORK/test$i" | head -20; fi
  echo "      $(grep -E '[0-9]+ runs,' "$WORK/test$i")"
done
finish
