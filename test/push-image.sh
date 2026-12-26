#!/usr/bin/env bash
# scripts/push-image.sh by hand and in CI, against a throwaway registry and a copy of a
# repository: the image arrives, and the command it prints has its commit and digest.
# ssh and sudo are stand-ins. Needs docker and crane. Takes about a minute.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d); NAME=push-image-test-$$; PORT=${PORT:-$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')}
trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true; docker buildx rm "$NAME" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
docker run -d --rm --name "$NAME" -p "127.0.0.1:$PORT:5000" registry:2 >/dev/null
fails=0
ok() { echo "ok    $1"; }
check() { local n=$1; shift; if "$@" >"$WORK/out" 2>&1; then ok "$n"; else echo "FAIL  $n"; sed 's/^/      /' "$WORK/out"; fails=$((fails + 1)); fi; }

keep() { "$@" > "$WORK/said"; }

mkdir -p "$WORK/bin"; export WORK
cat > "$WORK/bin/ssh" <<'SH'
#!/usr/bin/env bash
shift; exec bash -c "$*"
SH
cat > "$WORK/bin/sudo" <<'SH'
#!/usr/bin/env bash
record=$WORK/images-pushed
case "$1" in test) exit 0 ;; cat) echo secret ;; tee) [ ! -f "$WORK/full" ] || exit 1; tee -a "$record" ;; grep) grep "$2" "$3" "$record" ;; esac
SH
chmod +x "$WORK/bin/"*

# An app with a bare "origin".
repo() { git init -q -b main "$WORK/$1"; }
publish() { git -C "$WORK/$1" add -A; git -C "$WORK/$1" commit -q -m test; git clone -q --bare "$WORK/$1" "$WORK/00b5e2/$1.git"; git -C "$WORK/$1" remote add origin "$WORK/00b5e2/$1.git"; }
repo app; printf 'FROM scratch\nARG WORD=do-not-tell\nCOPY hello /hello\n' > "$WORK/app/Dockerfile"; echo hi > "$WORK/app/hello"; publish app
commit=$(git -C "$WORK/app" rev-parse HEAD)
echo "not committed" > "$WORK/app/hello"
export REGISTRY=127.0.0.1:$PORT
prints() { tail -n1 "$WORK/said" | grep -qx "scripts/propose-pin.sh $1 $commit $(crane digest "$REGISTRY/$1:$commit")${2:-}"; }

refuses() { local said; if said=$("$ROOT/scripts/$1" "${@:3}" 2>&1); then return 1; fi; [ "$(tail -n1 <<<"$said")" = "$1: $2" ]; }
check "an option it does not have is named" refuses push-image.sh "there is no option --no-pin" --no-pin "$WORK/app"
check "in ci-local.sh too" refuses ci-local.sh "there is no option --nothing" --nothing "$WORK/app"
check "an option without its value says so" refuses push-image.sh "--image needs a value" --image
check "--help is not an error" "$ROOT/scripts/push-image.sh" --help

check "by hand it builds and pushes" keep env PATH="$WORK/bin:$PATH" "$ROOT/scripts/push-image.sh" "$WORK/app"
check "what was not committed is not in the image" sh -c "crane export '$REGISTRY/app:$commit' - --platform linux/amd64 | tar -xO hello | grep -qx hi"
check "the last line is the command for infra, with the digest in the registry" prints app
check "the machine wrote down that digest" grep -q "^app $commit $(crane digest "$REGISTRY/app:$commit") 20" "$WORK/images-pushed"
touch "$WORK/full"
check "when it cannot be written down, it fails and proposes nothing" sh -c "! PATH='$WORK/bin:$PATH' '$ROOT/scripts/push-image.sh' '$WORK/app' | grep propose-pin"
rm "$WORK/full"

docker buildx create --name "$NAME" --driver-opt network=host >/dev/null
ci() { env BUILDX_BUILDER="$NAME" RELEASE_VIA=here IMAGE_COMMIT="$commit" GITHUB_OUTPUT="$WORK/outputs" "$ROOT/scripts/push-image.sh" "$@" "$WORK/app"; }
check "in CI it builds without pushing" ci --build-only --image other
check "in CI it builds and pushes" keep ci --image ci-app
check "and it prints the command, that it was a run" prints ci-app
check "the digest is an output" grep -q '^digest=sha256:' "$WORK/outputs"

# The provenance: in the image, by hand and in CI, without the build arguments.
provenance() { # image; prints the attestation
  local ref=$REGISTRY/$1 d
  d=$(crane manifest "$ref:$commit" | python3 -c 'import json,sys; print(next(m["digest"] for m in json.load(sys.stdin)["manifests"] if m.get("annotations",{}).get("vnd.docker.reference.type") == "attestation-manifest"))')
  crane blob "$ref@$(crane manifest "$ref@$d" | python3 -c 'import json,sys; print(json.load(sys.stdin)["layers"][0]["digest"])')"
}
told() { provenance "$1" | grep -q slsa.dev/provenance; }
quiet() { provenance "$1" > "$WORK/att" && ! grep -q "do-not-tell\|build-arg:WORD\|COPY hello" "$WORK/att"; }
amd64() { [ "$(crane config "$REGISTRY/$1:$commit" --platform linux/amd64 | python3 -c 'import json,sys; print(json.load(sys.stdin)["architecture"])')" = amd64 ]; }
CACHE_FLAGS="--build-arg WORD=do-not-tell"; export CACHE_FLAGS
check "with a build argument" ci --image ci-app
for i in app ci-app; do
  check "$i carries its provenance" told "$i"
  check "$i does not tell the build arguments nor the Dockerfile" quiet "$i"
  check "$i by tag is amd64" amd64 "$i"
done

[ "$fails" = 0 ] || { echo "$fails failed"; exit 1; }
echo "all passed"
