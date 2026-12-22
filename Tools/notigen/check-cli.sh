#!/bin/sh
set -eu

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cli="$package_dir/build/notigen"
sh "$package_dir/build.sh"

help_output=$("$cli" --help)
printf '%s' "$help_output" | grep -q 'notigen send'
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
expect_usage_error 2 send --title
expect_usage_error 2 send --sender mail --title Test
expect_usage_error 2 send --title '' --subtitle '' --body ''

json_error=$("$cli" --json not-a-command || true)
printf '%s' "$json_error" | python3 -c 'import json,sys; json.load(sys.stdin)' || {
  printf 'Expected parseable JSON error output\n' >&2
  exit 1
}

printf 'CLI smoke checks passed.\n'
