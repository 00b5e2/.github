#!/usr/bin/env bash
# Runs on a laptop what CI runs on a pull request, on a clean copy of the last commit:
#
#   ci-local.sh [options] [repository folder]
#
#   --browser      browser tests even if no screen changed; --no-browser never
#   --image        also build the container image
#   --status       publish the result on the commit in GitHub, as "ci-local"; the commit
#                  must be pushed
#
# What is not committed is not checked, so the result is about the commit it names.
# Needs git and what the repository uses: go, node and pnpm, docker, kubectl.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
browser=auto; image=0; status=0; repo=.
while [ $# -gt 0 ]; do
  case "$1" in
    --browser) browser=always ;; --no-browser) browser=never ;;
    --image) image=1 ;; --status) status=1 ;;
    -*) awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0"; exit 2 ;;
    *) repo=$1 ;;
  esac; shift
done
repo=$(git -C "$repo" rev-parse --show-toplevel)
commit=$(git -C "$repo" rev-parse HEAD)
name=$(git -C "$repo" remote get-url origin | sed -E 's#(\.git)?$##; s#.*[/:]([^/]+/[^/]+)$#\1#')
[ -z "$(git -C "$repo" status --porcelain)" ] || echo "note: there are changes that are not committed; they are not checked"

work=$(mktemp -d); folder=${name#*/}
trap 'git -C "$repo" worktree remove --force "$work/$folder" 2>/dev/null || true; rm -rf "$work"' EXIT
git -C "$repo" worktree add -q --detach "$work/$folder" "$commit"
cd "$work/$folder"
CI_BASE=$(git merge-base HEAD origin/main); export CI_BASE
export NEXT_TELEMETRY_DISABLED=1

report() { # success|failure
  [ "$status" = 1 ] || return 0
  gh api -X POST "repos/$name/statuses/$commit" -f state="$1" -f context=ci-local \
    -f description="ci-local.sh on a laptop, ${SECONDS}s" >/dev/null && echo "published on $commit"
}
run() { "$here/ci.sh" "$@" || { echo "FAILED: $name $commit"; report failure; exit 1; }; }

if [ -d .github/workflows ] && [ ! -f package.json ] && [ ! -f go.mod ]; then run lint .; fi
if [ -f go.mod ]; then run go .; fi
if [ -f package.json ]; then
  if [ "$browser" = auto ]; then
    if [ -f playwright.config.ts ] && "$here/ci.sh" screens .; then browser=always; else browser=never; fi
  fi
  if [ "$browser" = always ]; then SKIP_BUILD=1 run node .; run browser .; else run node .; fi
fi
if [ -f go/go.mod ]; then run go go; fi
run extras .
if [ "$image" = 1 ] && [ -f Dockerfile ]; then
  echo "== image"
  docker build --platform linux/amd64 -q -t "ci-local/$(basename "$name")" . >/dev/null \
    || { echo "FAILED: image of $name $commit"; report failure; exit 1; }
fi
echo "passed: $name $commit in ${SECONDS}s"
report success
