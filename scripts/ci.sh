#!/usr/bin/env bash
# The checks of every 00b5e2 repository. The shared workflows run this file and so does
# scripts/ci-local.sh, so a laptop and CI check the same.
#
#   ci.sh go <folder>       format, vet, test, build
#   ci.sh node <folder>     install, lint, typecheck, test, build
#   ci.sh browser <folder>  the Playwright tests, with their own build of the app
#   ci.sh lint <folder>     workflows and writing rules
#   ci.sh extras <folder>   what only one repository has: generated files, installers
#   ci.sh screens <folder>  succeeds when the last commit (or CI_BASE...) changes what a
#                           browser test can see
set -euo pipefail
stack=${1:-}; cd "${2:-.}"

step() { # name command...
  local name=$1 start=$SECONDS; shift
  if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::group::$name"; else echo "== $name"; fi
  local status=0; "$@" || status=$?
  [ -z "${GITHUB_ACTIONS:-}" ] || echo "::endgroup::"
  if [ "$status" != 0 ]; then echo "FAIL  $name ($((SECONDS - start))s)"; exit "$status"; fi
  echo "ok    $name ($((SECONDS - start))s)"
}
has_script() { node -e 'process.exit(require("./package.json").scripts?.[process.argv[1]] ? 0 : 1)' "$1"; }
script() { if has_script "$1"; then step "$1" pnpm run "$1"; fi; }

formatted() {
  local files; files=$(gofmt -l .)
  [ -z "$files" ] || { echo "Run gofmt on:"; echo "$files"; return 1; }
}

browser_script() { local s; for s in test:e2e test:overflow; do if has_script "$s"; then echo "$s"; return; fi; done; }

writing() {
  python3 - <<'PY'
import subprocess, sys
banned = {chr(0x00B7): "middle dot", chr(0x2014): "em dash", chr(0x2013): "en dash"}
bad = 0
for f in filter(None, subprocess.check_output(["git", "ls-files", "-z"]).decode().split(chr(0))):
    if "lock" in f:
        continue
    try:
        text = open(f, encoding="utf-8").read()
    except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError):
        continue
    for n, line in enumerate(text.splitlines(), 1):
        for ch, name in banned.items():
            if ch in line:
                print(f"::error file={f},line={n}::{name} found. Use a comma, a colon or a full stop.")
                bad += 1
print(f"{bad} problem(s)")
sys.exit(1 if bad else 0)
PY
}

workflows() {
  if command -v actionlint >/dev/null; then actionlint -color
  else docker run --rm -v "$PWD:/repo" -w /repo rhysd/actionlint:1.7.12 -color; fi
}

case "$stack" in
  go)
    [ -f go.mod ] || { echo "No go.mod, nothing to build."; exit 0; }
    step format formatted
    step vet go vet ./...
    # The limit is for one package, and 10 minutes if it is not said: a busy laptop passes that
    # without any test being stuck. One that hangs still ends, and says where.
    step test go test -race -count=1 -timeout 20m ./...
    step build go build ./...
    ;;
  node)
    [ -f package.json ] || { echo "No package.json, nothing to build."; exit 0; }
    if [ -f pnpm-lock.yaml ]; then step install pnpm install --frozen-lockfile; else step install pnpm install; fi
    script lint; script typecheck; script test
    # The browser tests build the app themselves; one build is enough.
    if [ "${SKIP_BUILD:-}" != 1 ]; then script build; fi
    ;;
  browser)
    name=$(browser_script); [ -n "$name" ] || { echo "No browser tests."; exit 0; }
    if [ -n "${GITHUB_ACTIONS:-}" ]; then step browsers pnpm exec playwright install --with-deps chromium webkit
    else step browsers pnpm exec playwright install chromium webkit; fi
    # Some configurations start a build that must exist already.
    grep -v '^ *//' playwright.config.ts | grep -q "pnpm build" || script build
    step "$name" pnpm run "$name"
    ;;
  screens)
    # In a pull request the checkout is a merge commit: its first parent is main.
    files=$(git diff --name-only "${CI_BASE:-HEAD^1}" HEAD) || exit 0
    echo "$files" | grep -qE '\.(tsx|jsx|css|svg|mdx)$|^(e2e|public|content|components|vendor)/|^test/.*\.spec\.|^(playwright|next)\.config|^package\.json$|^pnpm-lock\.yaml$'
    ;;
  lint)
    if [ -d .github/workflows ]; then step workflows workflows; fi
    step writing writing
    ;;
  extras)
    if [ -d clients/typescript ]; then
      step "TypeScript client" sh -c 'cd clients/typescript && pnpm install --frozen-lockfile && pnpm run check'
    fi
    if [ -d go/templates ]; then
      step "Go templates are current" git diff --exit-code --stat -- go/templates
    fi
    if [ -f scripts/install.sh ]; then step "install.sh" shellcheck -s sh scripts/install.sh; fi
    if [ -d cmd/dist ]; then step "binaries for every system" go run ./cmd/dist -out "$(mktemp -d)"; fi
    if [ -x scripts/validate.sh ]; then step manifests ./scripts/validate.sh; fi
    ;;
  *) awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0"; exit 2 ;;
esac
