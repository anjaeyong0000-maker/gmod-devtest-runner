#!/usr/bin/env bash
# Tests tools/devtest.sh by playing the server's part: wait for run.txt, then write a
# result.txt produced by the real runner (tests/make_result.lua).
#   bash tests/tools_test.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
pass=0; fail=0
check() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1: expected '$3', got '$2'"; fi; }

# Runs the helper in the background, answers like a server would, returns the exit code.
#   scenario <specs> <answer: real|other|none> [timeout]
scenario() {
	local specs=$1 answer=$2 to=${3:-20}
	local data; data=$(mktemp -d)
	DEVTEST_TIMEOUT=$to "$root/tools/devtest.sh" "$data" $specs > "$data/out.txt" 2>&1 &
	local pid=$!
	for _ in $(seq 1 40); do [ -f "$data/devtest/run.txt" ] && break; sleep 0.1; done
	got_run=$(cat "$data/devtest/run.txt" 2>/dev/null)
	rm -f "$data/devtest/run.txt" # the server consumes it
	sleep 1.1                     # the result must be newer than the request
	case $answer in
		real)  luajit "$root/tests/make_result.lua" x $got_run > "$data/devtest/result.txt" ;;
		other) luajit "$root/tests/make_result.lua" x fx_ok > "$data/devtest/result.txt" ;;
	esac
	wait $pid
	code=$?
	out=$(cat "$data/out.txt")
	rm -rf "$data"
}

scenario "fx_ok fx_skip" real
check "passing run: run.txt content" "$got_run" "fx_ok fx_skip"
check "passing run: exit 0" "$code" "0"
case $out in *"SUMMARY pass=1 fail=0"*"skip=1"*) r=yes ;; *) r=no ;; esac
check "passing run: result printed" "$r" "yes"

scenario "fx_ok fx_bad" real
check "failing run: exit 1" "$code" "1"

scenario "fx_ok,nope" real
check "commas accepted" "$got_run" "fx_ok nope"
check "unknown test: exit 1" "$code" "1"

scenario "fx_skip" other 3
check "someone else's result is not taken: exit 2" "$code" "2"

scenario "fx_ok" none 2
check "no answer: exit 2" "$code" "2"

data=$(mktemp -d)
"$root/tools/devtest.sh" "$data" 'fx_ok;rm' > /dev/null 2>&1
check "bad characters rejected" "$?" "2"
check "bad characters: no run.txt written" "$([ -f "$data/devtest/run.txt" ] && echo yes || echo no)" "no"
rm -rf "$data"

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
