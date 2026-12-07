#!/usr/bin/env bash
# Requests a gmod-devtest-runner run and waits for the result.
#
#   tools/devtest.sh <garrysmod/data dir> <test names...>
#   DEVTEST_TIMEOUT=120 tools/devtest.sh /srv/gmod/garrysmod/data 'example_*'
#
# Exit codes: 0 all passed or skipped, 1 something failed, 2 no result in time.
set -u
if [ $# -lt 2 ]; then
	echo "usage: $0 <garrysmod/data dir> <test names...>" >&2
	exit 2
fi
data_dir=$1; shift
specs=$(printf '%s ' "$@" | tr ',' ' ' | tr -s ' ' | sed 's/^ //; s/ $//')
case $specs in
	*[!A-Za-z0-9_\*\ ]*) echo "test names may only use letters, digits, _ and *: $specs" >&2; exit 2 ;;
esac
timeout=${DEVTEST_TIMEOUT:-900}
dir="$data_dir/devtest"
mkdir -p "$dir"
run_file="$dir/run.txt"
result_file="$dir/result.txt"

[ -f "$run_file" ] && echo "Another request is already waiting in run.txt; this one will run after it."
marker=$(mktemp)
touch -d '-1 second' "$marker" 2>/dev/null || touch "$marker"
printf '%s\n' "$specs" > "$run_file.tmp" && mv "$run_file.tmp" "$run_file"
echo "Requested: $specs"

end=$(( $(date +%s) + timeout ))
while [ "$(date +%s)" -lt "$end" ]; do
	sleep 0.5
	[ -f "$result_file" ] || continue
	[ "$result_file" -nt "$marker" ] || continue
	first=$(head -n 1 "$result_file" | tr -d '\r')
	case $first in *" run: $specs") ;; *) continue ;; esac
	grep -q '^SUMMARY ' "$result_file" || continue
	rm -f "$marker"
	cat "$result_file"
	bad=$(sed -n 's/^SUMMARY pass=[0-9]* fail=\([0-9]*\) error=\([0-9]*\) timeout=\([0-9]*\) aborted=\([0-9]*\) skip=[0-9]* unknown=\([0-9]*\).*/\1 \2 \3 \4 \5/p' "$result_file" \
		| awk '{print $1+$2+$3+$4+$5}')
	[ "${bad:-1}" = "0" ] && exit 0 || exit 1
done
rm -f "$marker"
echo "No result within ${timeout}s. Is the server running with gmod-devtest-runner, and is the data dir correct?" >&2
exit 2
