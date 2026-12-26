#!/usr/bin/env bash
# scripts/push-image.sh by hand and in CI, against a throwaway registry and copies of the
# repositories: the image arrives, its digest is the one proposed, and CI only names it.
# ssh, sudo and gh are stand-ins. Needs docker and crane. Takes about a minute.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d); NAME=push-image-test-$$; PORT=${PORT:-5059}
trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true; docker buildx rm "$NAME" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
docker run -d --rm --name "$NAME" -p "127.0.0.1:$PORT:5000" registry:2 >/dev/null
fails=0
ok() { echo "ok    $1"; }
check() { local n=$1; shift; if "$@" >"$WORK/out" 2>&1; then ok "$n"; else echo "FAIL  $n"; sed 's/^/      /' "$WORK/out"; fails=$((fails + 1)); fi; }

mkdir -p "$WORK/bin"
cat > "$WORK/bin/ssh" <<'SH'
#!/usr/bin/env bash
shift; exec bash -c "$*"
SH
cat > "$WORK/bin/sudo" <<'SH'
#!/usr/bin/env bash
case "$1" in test) exit 0 ;; cat) echo secret ;; esac
SH
cat > "$WORK/bin/gh" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$GH_LOG"
SH
chmod +x "$WORK/bin/"*
export GH_LOG=$WORK/gh.log

# An app and an infra, each with a bare "origin".
repo() { git init -q -b main "$WORK/$1"; }
publish() { git -C "$WORK/$1" add -A; git -C "$WORK/$1" commit -q -m test; git clone -q --bare "$WORK/$1" "$WORK/00b5e2/$1.git"; git -C "$WORK/$1" remote add origin "$WORK/00b5e2/$1.git"; }
repo app; printf 'FROM scratch\nCOPY hello /hello\n' > "$WORK/app/Dockerfile"; echo hi > "$WORK/app/hello"; publish app
repo infra; mkdir -p "$WORK/infra/scripts"
# shellcheck disable=SC2016 # meant for the script it writes
printf '#!/bin/sh\necho "$1 $2 $3" > pinned\n' > "$WORK/infra/scripts/pin-image.sh"; chmod +x "$WORK/infra/scripts/pin-image.sh"
echo none > "$WORK/infra/pinned"; publish infra
commit=$(git -C "$WORK/app" rev-parse HEAD); short=${commit:0:12}
echo "not committed" > "$WORK/app/hello"
export INFRA_REPO=$WORK/00b5e2/infra.git REGISTRY=127.0.0.1:$PORT
infra() { git -C "$INFRA_REPO" "$@"; }
digest() { crane digest "$REGISTRY/app:$commit"; }

check "by hand it builds and pushes" env PATH="$WORK/bin:$PATH" "$ROOT/scripts/push-image.sh" "$WORK/app"
check "what was not committed is not in the image" sh -c "crane export '$REGISTRY/app:$commit' - --platform linux/amd64 | tar -xO hello | grep -qx hi"
check "the pin is the digest in the registry" sh -c "[ \"\$(git -C '$INFRA_REPO' show 'pin/app-$short:pinned')\" = 'app $commit $(digest)' ]"
check "a pull request was opened" grep -q "pr create .*pin/app-$short" "$GH_LOG"

docker buildx create --name "$NAME" --driver-opt network=host >/dev/null
ci() { env BUILDX_BUILDER="$NAME" RELEASE_VIA=here IMAGE_COMMIT="$commit" INFRA_DEPLOY_KEY=key GITHUB_OUTPUT="$WORK/outputs" "$ROOT/scripts/push-image.sh" "$@" "$WORK/app"; }
check "in CI it builds without pushing" ci --build-only --image other
check "in CI it builds and pushes" ci --image ci-app
want=image/ci-app/$commit/$(crane digest "$REGISTRY/ci-app:$commit" | sed 's/sha256://')
check "CI names the image in infra" infra rev-parse "refs/heads/$want"
check "without a commit of its own" sh -c "[ \"\$(git -C '$INFRA_REPO' rev-parse '$want')\" = \"\$(git -C '$INFRA_REPO' rev-parse main)\" ]"
check "the digest is an output" grep -q '^digest=sha256:' "$WORK/outputs"

[ "$fails" = 0 ] || { echo "$fails failed"; exit 1; }
echo "all passed"
