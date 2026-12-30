#!/usr/bin/env bash
# AC210-6: editing SKILL.md keeps the trend but not the old runs in judge_variance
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
finish() { [ "$FAILED" = 0 ] && echo "RESULT AC210-6: pass" || echo "RESULT AC210-6: FAIL"; exit "$FAILED"; }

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

# An OpenAI-compatible model on loopback: agents get "Done", the judge gets the score in $WORK/score
# for `correctness` and 0 for the rest, so a run's total is that score.
echo 10 >"$WORK/score"
cat >"$WORK/stub.rb" <<'RUBY'
require 'socket'
require 'json'
dir = ARGV[0]
server = TCPServer.new('127.0.0.1', 0)
File.write("#{dir}/port.tmp", server.addr[1])
File.rename("#{dir}/port.tmp", "#{dir}/port")
loop do
  Thread.new(server.accept) do |socket|
    socket.gets
    length = 0
    while (line = socket.gets) && line != "\r\n"
      length = line.split(':', 2).last.to_i if line.downcase.start_with?('content-length:')
    end
    dimensions = { correctness: 30, skill_adherence: 25, code_quality: 20, test_coverage: 15, documentation: 10 }.to_h do |name, max|
      [name, { score: name == :correctness ? File.read("#{dir}/score").to_i : 0, max_score: max, reasoning: 'stub' }]
    end
    content = socket.read(length).include?('You are an objective judge') ? JSON.generate(dimensions: dimensions) : 'Done'
    body = JSON.generate(choices: [{ index: 0, finish_reason: 'stop', message: { role: 'assistant', content: content } }],
                         usage: { prompt_tokens: 1, completion_tokens: 1, total_tokens: 2 })
    socket.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
  ensure
    socket.close
  end
end
RUBY
ruby "$WORK/stub.rb" "$WORK" 2>"$WORK/stub.err" &
STUB_PID=$!
for _ in $(seq 100); do [ -f "$WORK/port" ] && break; sleep 0.1; done
[ -f "$WORK/port" ] || { echo "stub server did not start"; cat "$WORK/stub.err"; exit 2; }
use_mock() { echo '{"provider":"mock"}' >skill-bench.json; echo "# provider mock"; }
use() { # provider model
  printf '{"provider":"%s","config":{"model":"%s","api_key":"fake","base_url":"http://127.0.0.1:%s","request_path":"/v1/chat/completions"}}' \
    "$1" "$2" "$(cat "$WORK/port")" >skill-bench.json
  echo "# provider $1, model $2"
}

trend='"trend: #{j.dig("response", "trend").to_json}"'
use ollama model-a
echo 10 >"$WORK/score"; run e1 --skill s1
echo 20 >"$WORK/score"; run e1 --skill s1 --format json
check "before the edit: both runs counted" holds 'j.dig("response", "trend", "judge_variance", "n") == 2'

echo 'Edited' >>skills/s1/SKILL.md
echo "# SKILL.md edited"
echo 25 >"$WORK/score"; run e1 --skill s1 --format json
show "$trend"
check "first run after the edit has a trend (+5)" holds 'j.dig("response", "trend", "context_delta") == 5'
check "judge_variance leaves out the runs before the edit" holds '[nil, 1].include?(j.dig("response", "trend", "judge_variance", "n"))'
echo 28 >"$WORK/score"; run e1 --skill s1 --format json
show "$trend"
check "second run after the edit: n is 2 and the spread is 3" holds 'v = j.dig("response", "trend", "judge_variance"); v["n"] == 2 && v["spread"] == 3'
run e1 --skill s1
check "the report prints TREND" has_trend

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
