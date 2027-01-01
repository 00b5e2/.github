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
#
# Several can run at once, on the same repository too: each has its own copy. The browser
# tests of one repository go one at a time, because some start on a fixed port. The tests
# that want a database get one in docker with its own port: macOS only has 32 shared memory
# segments, and a Postgres of the tests that is killed keeps one.
# Needs git, python3 and what the repository uses: go, node and pnpm, docker, kubectl. A
# repository with a surface.json also needs gh: scripts/parity.py reads the others, in the
# branch with the same name, or in the one that PARITY_BRANCH says.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d); database=""; repo=.; folder=none
trap 'cd /; [ -z "$database" ] || docker rm -f -v "$database" >/dev/null 2>&1 || true; git -C "$repo" worktree remove --force "$work/$folder" 2>/dev/null || true; rm -rf "$work"' EXIT
browser=auto; image=0; status=0
usage() { awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0"; }
while [ $# -gt 0 ]; do
  case "$1" in
    --browser) browser=always ;; --no-browser) browser=never ;;
    --image) image=1 ;; --status) status=1 ;;
    -h | --help) usage; exit 0 ;;
    -*) usage >&2; echo "ci-local.sh: there is no option $1" >&2; exit 2 ;;
    *) repo=$1 ;;
  esac; shift
done
repo=$(git -C "$repo" rev-parse --show-toplevel)
commit=$(git -C "$repo" rev-parse HEAD)
branch=${PARITY_BRANCH:-$(git -C "$repo" symbolic-ref -q --short HEAD || true)}
name=$(git -C "$repo" remote get-url origin | sed -E 's#(\.git)?$##; s#.*[/:]([^/]+/[^/]+)$#\1#')
[ -z "$(git -C "$repo" status --porcelain)" ] || echo "note: there are changes that are not committed; they are not checked"

if [ "$status" = 1 ]; then
  gh api "repos/$name/commits/$commit" -q .sha >/dev/null || { echo "$commit is not in $name on GitHub: push it first"; exit 1; }
fi

folder=${name#*/}
git -C "$repo" worktree add -q --detach "$work/$folder" "$commit"
cd "$work/$folder"
CI_BASE=$(git merge-base HEAD origin/main); export CI_BASE
export NEXT_TELEMETRY_DISABLED=1

report() { # success|failure
  [ "$status" = 1 ] || return 0
  gh api -X POST "repos/$name/statuses/$commit" -f state="$1" -f context=ci-local \
    -f description="ci-local.sh on a laptop, ${SECONDS}s" >/dev/null && echo "published on $commit"
}
# One at a time on this computer. The system frees it when this script ends, however it ends.
turn() {
  mkdir -p "$HOME/.cache/00b5e2"; exec 9>"$HOME/.cache/00b5e2/ci-local-$1.lock"
  python3 -c 'import fcntl, sys
try: fcntl.flock(9, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    print("waiting for another run:", sys.argv[1], flush=True); fcntl.flock(9, fcntl.LOCK_EX)' "$1"
}
start_database() {
  docker info >/dev/null 2>&1 || { echo "note: docker is not running; the tests start their own Postgres"; return 0; }
  # It ends by itself after an hour if this script is killed.
  database=$(docker run -d --rm -p 127.0.0.1::5432 --tmpfs /var/lib/postgresql/data \
    -e POSTGRES_USER=test -e POSTGRES_PASSWORD=test -e POSTGRES_DB=test postgres:17-alpine timeout 3600 docker-entrypoint.sh postgres)
  for _ in $(seq 60); do
    if docker exec "$database" pg_isready -q -h 127.0.0.1 -U test 2>/dev/null; then
      TEST_DATABASE_URL="postgres://test:test@$(docker port "$database" 5432/tcp | head -n1)/test?sslmode=disable"; export TEST_DATABASE_URL; return 0
    fi; sleep 1
  done
  echo "the database for the tests did not start"; return 1
}
run() { "$here/ci.sh" "$@" 9>&- || { echo "FAILED: $name $commit"; report failure; exit 1; }; }

if [ -d .github/workflows ] && [ ! -f package.json ] && [ ! -f go.mod ]; then run lint .; fi
if [ -f go.mod ]; then
  if grep -q embedded-postgres go.mod && [ -z "${TEST_DATABASE_URL:-}" ]; then start_database; fi
  run go .
fi
if [ -f package.json ]; then
  if [ "$browser" = auto ]; then
    if [ -f playwright.config.ts ] && "$here/ci.sh" screens .; then browser=always; else browser=never; fi
  fi
  if [ "$browser" = always ]; then 
    SKIP_BUILD=1 run node .; turn "browser-$folder"
    # With CI, Playwright never tests a server that another copy left on the port.
    CI=1 run browser .; exec 9>&-
  else run node .; fi
fi
if [ -f go/go.mod ]; then run go go; fi
run extras .
# Every surface can do the same: api, console, CLI, MCP, and the apps when they exist.
if [ -f surface.json ]; then
  echo "== parity"
  PARITY_BRANCH=$branch python3 "$here/parity.py" --here . || { echo "FAILED: $name $commit"; report failure; exit 1; }
fi
if [ "$image" = 1 ] && [ -f Dockerfile ]; then
  echo "== image"
  "$here/push-image.sh" --build-only --commit "$commit" . \
    || { echo "FAILED: image of $name $commit"; report failure; exit 1; }
fi
echo "passed: $name $commit in ${SECONDS}s"
report success
