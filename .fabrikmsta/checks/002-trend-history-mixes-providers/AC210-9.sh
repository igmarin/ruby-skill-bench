#!/usr/bin/env bash
# AC210-9: the project's own checks pass and the changelog describes the change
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
finish() { [ "$FAILED" = 0 ] && echo "RESULT AC210-9: pass" || echo "RESULT AC210-9: FAIL"; exit "$FAILED"; }

# The three static checks run beside the test suite, which takes most of the time.
TASKS=("rake test" "rubocop" "rake reek" "rake yard:coverage")
PIDS=()
for i in "${!TASKS[@]}"; do
  # shellcheck disable=SC2086
  bundle exec ${TASKS[$i]} >"$WORK/log$i" 2>&1 &
  PIDS+=($!)
done
for i in "${!TASKS[@]}"; do
  wait "${PIDS[$i]}"; status=$?
  check "bundle exec ${TASKS[$i]} (exit $status)" test "$status" = 0
  if [ "$status" = 0 ]; then
    grep -E 'runs, .*assertions|files inspected|total warnings|YARD doc coverage' "$WORK/log$i" | sed 's/^/      /'
  else
    tail -15 "$WORK/log$i"
  fi
done
ENTRIES=$(ruby -e 'part = File.read("CHANGELOG.md")[/^## \[Unreleased\].*?(?=^## \[|\z)/m].to_s
  puts part.scan(/^- .*(?:\n  .*)*/).grep(/#210\b/)')
check "CHANGELOG.md describes #210 under ## [Unreleased]" test -n "$ENTRIES"
echo "$ENTRIES" | cut -c1-110 | sed 's/^/      /'
finish
