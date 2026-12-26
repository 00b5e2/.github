#!/usr/bin/env bash
# scripts/push-image.sh by hand and in CI, against a throwaway registry and a copy of a
# repository: the image arrives, and the command it prints has its commit and digest.
# ssh and sudo are stand-ins. Needs docker and crane. Takes about a minute.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d); NAME=push-image-test-$$; PORT=${PORT:-5059}
trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true; docker buildx rm "$NAME" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
docker run -d --rm --name "$NAME" -p "127.0.0.1:$PORT:5000" registry:2 >/dev/null
fails=0
ok() { echo "ok    $1"; }
check() { local n=$1; shift; if "$@" >"$WORK/out" 2>&1; then ok "$n"; else echo "FAIL  $n"; sed 's/^/      /' "$WORK/out"; fails=$((fails + 1)); fi; }

keep() { "$@" > "$WORK/said"; }

mkdir -p "$WORK/bin"
cat > "$WORK/bin/ssh" <<'SH'
#!/usr/bin/env bash
shift; exec bash -c "$*"
SH
cat > "$WORK/bin/sudo" <<'SH'
#!/usr/bin/env bash
case "$1" in test) exit 0 ;; cat) echo secret ;; esac
SH
chmod +x "$WORK/bin/"*

# An app with a bare "origin".
repo() { git init -q -b main "$WORK/$1"; }
publish() { git -C "$WORK/$1" add -A; git -C "$WORK/$1" commit -q -m test; git clone -q --bare "$WORK/$1" "$WORK/00b5e2/$1.git"; git -C "$WORK/$1" remote add origin "$WORK/00b5e2/$1.git"; }
repo app; printf 'FROM scratch\nCOPY hello /hello\n' > "$WORK/app/Dockerfile"; echo hi > "$WORK/app/hello"; publish app
commit=$(git -C "$WORK/app" rev-parse HEAD)
echo "not committed" > "$WORK/app/hello"
export REGISTRY=127.0.0.1:$PORT
prints() { tail -n1 "$WORK/said" | grep -qx "scripts/propose-pin.sh $1 $commit $(crane digest "$REGISTRY/$1:$commit")"; }

check "by hand it builds and pushes" keep env PATH="$WORK/bin:$PATH" "$ROOT/scripts/push-image.sh" "$WORK/app"
check "what was not committed is not in the image" sh -c "crane export '$REGISTRY/app:$commit' - --platform linux/amd64 | tar -xO hello | grep -qx hi"
check "the last line is the command for infra, with the digest in the registry" prints app

docker buildx create --name "$NAME" --driver-opt network=host >/dev/null
ci() { env BUILDX_BUILDER="$NAME" RELEASE_VIA=here IMAGE_COMMIT="$commit" GITHUB_OUTPUT="$WORK/outputs" "$ROOT/scripts/push-image.sh" "$@" "$WORK/app"; }
check "in CI it builds without pushing" ci --build-only --image other
check "in CI it builds and pushes" keep ci --image ci-app
check "and it prints the same command" prints ci-app
check "the digest is an output" grep -q '^digest=sha256:' "$WORK/outputs"

[ "$fails" = 0 ] || { echo "$fails failed"; exit 1; }
echo "all passed"
