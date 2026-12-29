#!/bin/bash
# Runs all of logic's tests several times faster than `dart test`, which
# compiles every test file by itself:
#
#   tool/test_logic.sh
#
# Bundles the test files into shards, compiling each bundle once, and splits
# the few slow files up by test, then works through them on two thirds of the
# cores. Files with a library annotation (@Tags) or an async main only work as
# their own entry point, so they run unbundled. Prints each failing shard's
# output and the total passed; exits 1 if any shard failed. The tests in a
# bundle share an isolate; CI runs them apart.
#
# cspell:ignore getconf NPROCESSORS ONLN
#
# TIMES=<dir> keeps each shard's JSON report, to see which tests are slow.
set -uo pipefail
cd "$(dirname "$0")/../logic" || exit 1
jobs=$(($(getconf _NPROCESSORS_ONLN) * 2 / 3))
[ "$jobs" -gt 0 ] || jobs=1
bundles=6
# Files that take minutes, longest tests first, and how many ways to split
# each.
slow=(
  "test/solver/farming_strategy_test.dart 6"
  "test/solver/strategy_test.dart 6"
  "test/batching/batch_modifiers_test.dart 6"
  "test/batching/batch_gathering_test.dart 6"
  "test/batching/batch_production_test.dart 6"
  "test/batching/skill_batch_test.dart 4"
)
work=.dart_tool/test_bundles.$$
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT

unbundled=()
files=()
while IFS= read -r file; do
  [[ " ${slow[*]} " == *" $file "* ]] && continue
  if grep -qE '^@(Tags|Timeout|Skip|TestOn|OnPlatform|Retry)\(|^[^ ].*main\(\) async' "$file"; then
    unbundled+=("$file")
  else
    files+=("$file")
  fi
done < <(find test -name '*_test.dart' | sort)

# One line per shard: its name, then its `dart test` arguments.
{
  [ ${#unbundled[@]} -gt 0 ] && echo "unbundled -j 4 ${unbundled[*]}"
  for entry in "${slow[@]}"; do
    read -r file parts <<<"$entry"
    for ((shard = 0; shard < parts; shard++)); do
      echo "$(basename "$file" .dart)$shard --total-shards $parts --shard-index $shard $file"
    done
  done
  for ((shard = 0; shard < bundles; shard++)); do
    {
      echo "import 'package:test/test.dart';"
      for ((i = shard; i < ${#files[@]}; i += bundles)); do
        echo "import '../../${files[$i]}' as t$i;"
      done
      echo 'void main() {'
      for ((i = shard; i < ${#files[@]}; i += bundles)); do
        echo "  group('${files[$i]}', t$i.main);"
      done
      echo '}'
    } >"$work/bundle${shard}_test.dart"
    echo "bundle$shard $work/bundle${shard}_test.dart"
  done
} >"$work/shards"

export work
# shellcheck disable=SC2016
xargs -P "$jobs" -L 1 bash -c '
  name=$1; shift
  dart test -r failures-only --file-reporter "json:$work/$name.json" "$@" \
    >"$work/$name.log" 2>&1 || touch "$work/$name.failed"
' _ <"$work/shards"

[ -n "${TIMES:-}" ] && cp "$work"/*.json "$TIMES"
passed=0
for log in "$work"/*.log; do
  count=$(tail -20 "$log" | grep -oE '\+[0-9]+' | tail -1)
  passed=$((passed + ${count:-0}))
done
echo "$passed passed"
status=0
for failure in "$work"/*.failed; do
  [ -e "$failure" ] || continue
  status=1
  echo "=== $(basename "$failure" .failed) failed"
  cat "${failure%.failed}.log"
done
exit $status
