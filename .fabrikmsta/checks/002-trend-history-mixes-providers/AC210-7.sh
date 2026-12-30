#!/usr/bin/env bash
# AC210-7: JSON reports gain model and versions and keep every 2.2.2 key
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
finish() { [ "$FAILED" = 0 ] && echo "RESULT AC210-7: pass" || echo "RESULT AC210-7: FAIL"; exit "$FAILED"; }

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

# Name and type of every key in the JSON of the v2.2.2 CLI for this mock project, read from its real output.
# "?" is a value that was null there. Dimension names stand for each of the five dimensions.
cat >"$WORK/types.rb" <<'RUBY'
require 'json'
DIMENSIONS = %w[correctness skill_adherence code_quality test_coverage documentation].freeze
per_dimension = ->(value) { DIMENSIONS.to_h { |name| [name, value] } }
side = { 'score' => Integer, 'max_score' => Integer, 'reasoning' => String }
spread = { 'mean' => Float, 'min' => Integer, 'max' => Integer }
RUN = {
  'success' => true, 'eval_name' => String, 'skill_name' => String, 'provider_name' => String,
  'tokens' => { 'prompt_tokens' => Integer, 'completion_tokens' => Integer, 'total_tokens' => Integer },
  'cost' => '?', 'cut_off' => Array,
  'response' => {
    'report' => {
      'verdict' => false, 'baseline_total' => Integer, 'context_total' => Integer, 'total_delta' => Integer,
      'criteria' => { 'pass_threshold' => Integer, 'minimum_delta' => Integer },
      'deltas' => per_dimension[Integer], 'baseline_scores' => per_dimension[Integer], 'context_scores' => per_dimension[Integer],
      'dimensions' => per_dimension[{ 'baseline' => side, 'context' => side }]
    },
    'trend' => {
      'baseline_trend' => String, 'context_trend' => String, 'baseline_delta' => Integer, 'context_delta' => Integer,
      'previous_run' => String, 'judge_variance' => { 'n' => Integer, 'mean' => Float, 'stddev' => Float, 'spread' => Float }
    },
    'baseline_iterations' => Array, 'context_iterations' => Array
  }
}.freeze
ALL = {
  'passed' => Integer, 'failed' => Integer, 'total' => Integer, 'tokens' => Integer, 'cost' => '?',
  'worst_delta' => { 'eval_name' => String, 'delta' => Numeric }, 'cut_off' => Array
}.freeze
RUNS = {
  'eval_name' => String, 'requested' => Integer, 'completed' => Integer, 'failures' => Array,
  'baseline' => spread, 'context' => spread, 'delta' => spread
}.freeze

def problems(expected, actual, path = '')
  return (actual.is_a?(Hash) ? expected.flat_map { |k, v| actual.key?(k) ? problems(v, actual[k], "#{path}.#{k}") : ["#{path}.#{k} is missing"] } : ["#{path} is not an object"]) if expected.is_a?(Hash)

  same = case expected
         when '?' then actual.nil?
         when true, false then actual == expected
         else actual.is_a?(expected)
         end
  same ? [] : ["#{path} is #{actual.inspect[0, 40]}, expected #{expected}"]
end

shape, file, model, version = ARGV
json = JSON.parse(File.read(file))
found = problems(shape == 'run' ? RUN : ALL, json)
found += problems(RUNS, json['runs']&.first, '.runs[0]') if shape == 'all-runs'
found << ".model is #{json['model'].inspect}, expected #{model}" unless json['model'] == model
found << ".gem_version is #{json['gem_version'].inspect}, expected #{version}" unless json['gem_version'] == version
found << '.schema_version is missing or null' if json['schema_version'].nil?
puts "      keys: #{json.keys.join(' ')}"
puts "      model=#{json['model'].inspect} gem_version=#{json['gem_version'].inspect} schema_version=#{json['schema_version'].inspect}"
puts found.map { |line| "      #{line}" }
exit found.empty?
RUBY
VERSION=$(ruby -r"$ROOT/lib/skill_bench/version" -e 'print SkillBench::VERSION')

run e1 --skill s1
run e1 --skill s1 --format json
check "run --format json: new keys present, every 2.2.2 key keeps its name and type" ruby "$WORK/types.rb" run "$WORK/out" mock "$VERSION"
run --all --skill s1 --format json
check "run --all --format json: the same" ruby "$WORK/types.rb" all "$WORK/out" mock "$VERSION"
run --all --skill s1 --runs 2 --format json
check "run --all --runs 2 --format json: the same, with runs" ruby "$WORK/types.rb" all-runs "$WORK/out" mock "$VERSION"
use ollama model-a
sb run e1 --skill s1 --format json >"$WORK/out" 2>"$WORK/err"
check "model is the configured one" holds 'j["model"] == "model-a"'
sb run --all --skill s1 --format json >"$WORK/out" 2>"$WORK/err"
check "and in run --all" holds 'j["model"] == "model-a"'

# The ticket's own step to verify, one process per file, side by side.
cd "$ROOT" || exit 2
PIDS=() FILES=(test/services/json_formatter_test.rb test/services/summary_formatter_test.rb)
for i in "${!FILES[@]}"; do
  bundle exec ruby -Itest "${FILES[$i]}" >"$WORK/test$i" 2>&1 &
  PIDS+=($!)
done
for i in "${!FILES[@]}"; do
  if wait "${PIDS[$i]}"; then ok "${FILES[$i]}"; else bad "${FILES[$i]}"; grep -A8 -E '^ *[0-9]+\) ' "$WORK/test$i" | head -20; fi
  echo "      $(grep -E '[0-9]+ runs,' "$WORK/test$i")"
done
finish
