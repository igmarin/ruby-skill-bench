#!/usr/bin/env bash
# AC210-10: a changed task.md or criteria.json starts a new trend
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
finish() { [ "$FAILED" = 0 ] && echo "RESULT AC210-10: pass" || echo "RESULT AC210-10: FAIL"; exit "$FAILED"; }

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

run e1 --skill s1
run e1 --skill s1
check "control: an unchanged eval prints TREND" has_trend
echo 'Also handle empty input.' >>evals/e1/task.md
run e1 --skill s1
check "first run after task.md changed prints no TREND" no_trend
run e1 --skill s1
check "second run after it prints TREND" has_trend
ruby -rjson -e 'f = "evals/e1/criteria.json"; c = JSON.parse(File.read(f)); c["pass_threshold"] = 60; File.write(f, JSON.pretty_generate(c))'
run e1 --skill s1
check "first run after criteria.json changed prints no TREND" no_trend
run e1 --skill s1
check "second run after it prints TREND" has_trend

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
