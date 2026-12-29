#!/bin/bash
# cspell:ignore startswith
# Lands pull requests and waits until the web build has them:
#
#   tool/land.sh <pr>...
#
# Turns on auto-merge (squash) for each, keeps it up to date with main, and
# waits for it to merge. Then waits for the newest main to deploy, updates the
# main checkout, and removes each PR's worktree and local branch, leaving any
# with unlanded work. Exits 1 as soon as a check or the deploy fails.
set -uo pipefail
[ $# -gt 0 ] || { echo "usage: tool/land.sh <pr>..." >&2; exit 2; }
main=$(dirname "$(git -C "$(dirname "$0")" rev-parse --path-format=absolute --git-common-dir)")
cd "$main" || exit 1

# gh prints hints on stderr.
quiet() { "$@" 2>/dev/null; }
field() { quiet gh pr view "$1" --json "$2" -q ".$2"; }

# GitHub sometimes refuses this (say, while it works out whether the PR
# conflicts), so wait_for_merge asks again until it holds.
auto_merge() { quiet gh pr merge "$1" --auto --squash >/dev/null; }

wait_for_merge() {
  local pr=$1 failed
  for _ in $(seq 120); do
    case "$(field "$pr" state)" in
      MERGED) echo "#$pr merged"; return ;;
      CLOSED) echo "#$pr was closed"; return 1 ;;
    esac
    case "$(field "$pr" mergeStateStatus)" in
      DIRTY) echo "#$pr conflicts with main"; return 1 ;;
      BEHIND) quiet gh pr update-branch "$pr" >/dev/null ;;
    esac
    # Codecov doesn't block merging, and fails until every package reports.
    failed=$(quiet gh pr checks "$pr" --json name,bucket,link -q '.[]
      | select(.bucket == "fail" and (.name | startswith("codecov") | not))
      | "\(.name) \(.link)"')
    if [ -n "$failed" ]; then
      echo "#$pr failed checks:"; echo "$failed"; return 1
    fi
    [ -n "$(field "$pr" autoMergeRequest)" ] || auto_merge "$pr"
    sleep 30
  done
  echo "#$pr did not merge within an hour"; return 1
}

wait_for_deploy() {
  local sha run
  for _ in $(seq 60); do
    git fetch -q origin main
    sha=$(git rev-parse origin/main)
    run=$(quiet gh run list --workflow deploy-web.yml --commit "$sha" \
      --json conclusion,url -q '.[0] | "\(.conclusion) \(.url)"')
    case "$run" in
      success*) echo "deployed ${sha:0:8}"; return ;;
      failure*|cancelled*) echo "deploy failed: $run"; return 1 ;;
    esac
    sleep 20
  done
  echo "deploy did not finish within 20 minutes"; return 1
}

clean_up() {
  local pr=$1 branch head path
  branch=$(field "$pr" headRefName)
  head=$(field "$pr" headRefOid)
  git show-ref -q --verify "refs/heads/$branch" || return
  # The branch may be behind the PR (update-branch) but not ahead of it.
  quiet git fetch -q origin "refs/pull/$pr/head"
  if ! quiet git merge-base --is-ancestor "$branch" "$head"; then
    echo "kept $branch: it has commits #$pr did not land"; return
  fi
  path=$(git worktree list --porcelain |
    awk -v b="branch refs/heads/$branch" '/^worktree /{p=substr($0,10)} $0==b{print p}')
  if [ "$path" = "$main" ]; then
    echo "kept $branch: the main checkout is on it"; return
  fi
  if [ -n "$path" ] && ! quiet git worktree remove "$path"; then
    echo "kept $path: it has uncommitted files"; return
  fi
  git branch -q -D "$branch" && echo "removed $branch"
}

for pr in "$@"; do auto_merge "$pr"; done
for pr in "$@"; do wait_for_merge "$pr" || exit 1; done
wait_for_deploy; deployed=$?
if [ "$(git branch --show-current)" = main ]; then
  quiet git merge -q --ff-only origin/main || echo "main checkout not updated"
fi
for pr in "$@"; do clean_up "$pr"; done
exit $deployed
