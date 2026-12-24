#!/bin/bash
# Makes a worktree ready to work in, on a new branch from the latest main:
#
#   tool/new_worktree.sh <branch>
#
# It goes in .claude/worktrees/<branch>, which survives a reboot, shares the
# main checkout's Melvor data caches, and has its packages fetched. The last
# line printed is its path. tool/land.sh removes it once its PR lands.
set -euo pipefail
branch=${1:?usage: tool/new_worktree.sh <branch>}
main=$(dirname "$(git -C "$(dirname "$0")" rev-parse --path-format=absolute --git-common-dir)")
path="$main/.claude/worktrees/$branch"

git -C "$main" fetch -q origin main
git -C "$main" worktree add -q --no-track -b "$branch" "$path" origin/main
for package in logic ui; do
  if [ -d "$main/$package/.cache" ]; then
    ln -s "$main/$package/.cache" "$path/$package/.cache"
  else
    echo "No $package/.cache in $main: see warm_cache.dart in CLAUDE.md" >&2
  fi
done
# Before any `dart format`, which needs the packages to pick the right style.
(cd "$path/logic" && dart pub get >/dev/null)
(cd "$path/ui" && flutter pub get >/dev/null)
echo "$path"
