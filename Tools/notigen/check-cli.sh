#!/bin/sh
set -eu

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cli="$package_dir/build/notigen"
sh "$package_dir/build.sh"

help_output=$("$cli" --help)
printf '%s' "$help_output" | grep -q 'notigen send'
batch_help=$("$cli" batch --help)
printf '%s' "$batch_help" | grep -q 'interval-ms'
printf '%s' "$help_output" | grep -q 'senders'
printf '%s' "$help_output" | grep -q 'fakeapp, fakemail, or fakechat'
run_help=$($cli run --help)
printf '%s' "$run_help" | grep -q 'SCENARIO.json'
[ "$("$cli" --version)" = "0.1.0" ]

expect_usage_error() {
  expected=$1
  shift
  set +e
  "$cli" "$@" >/dev/null 2>/dev/null
  actual=$?
  set -e
  [ "$actual" -eq "$expected" ]
}

expect_usage_error 2 unknown-command
expect_usage_error 2 doctor
expect_usage_error 2 sender list
expect_usage_error 2 sender authorize --sender fakeapp
expect_usage_error 2 status extra
expect_usage_error 2 send --title
expect_usage_error 2 send --sender unknown --title Test
expect_usage_error 2 send --title '' --subtitle '' --body ''
expect_usage_error 2 batch --count 0
expect_usage_error 2 batch --count 101
expect_usage_error 2 batch --count 1001 --force
expect_usage_error 2 batch --interval-ms -1
expect_usage_error 2 batch --interval-ms 86400001
expect_usage_error 2 batch --grouping invalid
expect_usage_error 2 batch --grouping unique --thread wrong-place
expect_usage_error 2 batch --senders fakeapp,unknown
expect_usage_error 2 batch --senders fakemail,fakemail
expect_usage_error 2 batch --sender fakeapp --senders fakemail,fakechat
expect_usage_error 2 run
expect_usage_error 2 run /no/such/notigen-scenario.json
expect_usage_error 2 list
expect_usage_error 2 list --sender fakeapp --run run-123
expect_usage_error 2 clear
expect_usage_error 2 clear --sender fakemail
expect_usage_error 2 clear --run 'invalid/run'
expect_usage_error 2 batch --count 1 --output /no/such/notigen-m2-directory/run.json

json_error=$("$cli" --json not-a-command || true)
printf '%s' "$json_error" | python3 -c 'import json,sys; json.load(sys.stdin)' || {
  printf 'Expected parseable JSON error output\n' >&2
  exit 1
}
json_batch_error=$("$cli" batch --count 0 --json || true)
printf '%s' "$json_batch_error" | python3 -c 'import json,sys; json.load(sys.stdin)' || {
  printf 'Expected parseable JSON batch error output\n' >&2
  exit 1
}

printf 'CLI smoke checks passed.\n'
