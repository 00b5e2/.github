#!/usr/bin/env bash
# A form that is open during a release is taken by the next version. Versions of a small
# Next.js site (test/site) are built with push-image.sh, and a form of one is sent to the
# other. The Keychain and ssh are stand-ins, and the registry is thrown away. Needs docker,
# crane and node. Takes a few minutes: the images are amd64, as in production.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d); NAME=open-forms-test-$$; servers=(); export WORK
trap 'kill ${servers[@]+"${servers[@]}"} 2>/dev/null || true; docker rm -f "$NAME" >/dev/null 2>&1 || true; docker buildx rm "$NAME" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
docker run -d --rm --name "$NAME" -p 127.0.0.1::5000 registry:2 >/dev/null
REGISTRY=127.0.0.1:$(docker port "$NAME" 5000/tcp | head -n1 | cut -d: -f2); export REGISTRY
docker buildx create --name "$NAME" --driver-opt network=host >/dev/null; export BUILDX_BUILDER=$NAME
fails=0
check() { local n=$1; shift; if "$@" >"$WORK/out" 2>&1; then echo "ok    $n"; else echo "FAIL  $n"; tail -n 40 "$WORK/out" | sed 's/^/      /'; fails=$((fails + 1)); fi; }

# The stand-ins. The one of the Keychain writes down its arguments, as `ps` would show them.
mkdir -p "$WORK/bin" "$WORK/keys" "$WORK/00b5e2"
cat > "$WORK/bin/ssh" <<'SH'
#!/usr/bin/env bash
shift; exec bash -c "$*"
SH
cat > "$WORK/bin/sudo" <<'SH'
#!/usr/bin/env bash
case "$1" in test) exit 0 ;; cat) echo secret ;; tee) tee -a "$WORK/images-pushed" ;; grep) grep "$2" "$3" "$WORK/images-pushed" ;; esac
SH
cat > "$WORK/bin/security" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$WORK/arguments"
[ ! -f "$WORK/locked" ] || exit 1
if [ "$1" = -i ]; then
  read -r -a w; for i in "${!w[@]}"; do case "${w[i]}" in -s) s=${w[i+1]} ;; -w) k=${w[i+1]} ;; esac; done
  printf '%s\n' "$k" > "$WORK/keys/$s"
else
  while [ $# -gt 0 ]; do [ "$1" != -s ] || s=$2; shift; done; cat "$WORK/keys/$s"
fi
SH
cat > "$WORK/bin/docker" <<SH
#!/usr/bin/env bash
echo "\$*" >> "$WORK/arguments"; exec "$(command -v docker)" "\$@"
SH
chmod +x "$WORK/bin/"*; PATH=$WORK/bin:$PATH
key() { cat "$WORK/keys/server-actions-key-site"; }

cp -R "$ROOT/test/site" "$WORK/site"; cd "$WORK/site"; rm -rf node_modules .next
git init -q -b main; git add -A; git commit -q -m one; one=$(git rev-parse HEAD)
git clone -q --bare . "$WORK/00b5e2/site.git"; git remote add origin "$WORK/00b5e2/site.git"
publish() { "$ROOT/scripts/push-image.sh" . > "$WORK/said" 2>&1; local r=$?; cat "$WORK/said" >> "$WORK/log"; cat "$WORK/said"; return $r; }
says() { local words=$1; shift; ! "$@" > "$WORK/words" 2>&1 && grep -q "$words" "$WORK/words"; }

check "without a key it does not build, and says how to make it" says "has no key for its server actions.*site-key.sh make site" publish
check "in CI it says which secret is missing" says "SERVER_ACTIONS_KEY of the repository is missing" env RELEASE_VIA=here IMAGE_COMMIT="$one" "$ROOT/scripts/push-image.sh" .
check "a Dockerfile that would take an old build from the cache is refused" says "no ARG SERVER_ACTIONS_FINGERPRINT" sh -c "sed /^ARG/d Dockerfile > '$WORK/Dockerfile' && '$ROOT/scripts/push-image.sh' --build-only --commit HEAD --dockerfile '$WORK/Dockerfile' ."
check "docker alone says it too" says "server-actions-key" docker build --platform linux/amd64 .
# First, so its layers are there to be taken by mistake.
check "ci-local builds with a key made up" "$ROOT/scripts/push-image.sh" --build-only --commit HEAD .

"$ROOT/scripts/site-key.sh" make site 2>> "$WORK/log"; first=$(key)
"$ROOT/scripts/site-key.sh" make site 2>> "$WORK/log"
check "a key is made only once" test "$first" = "$(key)"
check "one version is published" publish

# The next version: another page, another action, and the same two forms.
sed -i.bak 's/version one/version two/; s/<main>/<main title="new">/' app/page.js; rm app/page.js.bak
printf '\nexport async function other() {\n  redirect("/other");\n}\n' >> app/actions.js
git commit -q -am two; two=$(git rev-parse HEAD); git push -q origin main
check "and the next one" publish
"$ROOT/scripts/site-key.sh" rotate site 2>> "$WORK/log"
git commit -q --allow-empty -m three; three=$(git rev-parse HEAD); git push -q origin main
check "and one after the key was changed" publish

# The files of the published image, with the Node.js of this computer: the image is amd64,
# and a laptop may only be able to build that, not to run it.
serve() { # folder commit; leaves the address in $at
  mkdir "$WORK/$1"; crane export "$REGISTRY/site:$2" "$WORK/$1.tar" --platform linux/amd64; tar -xf "$WORK/$1.tar" -C "$WORK/$1" app
  local port; port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
  (cd "$WORK/$1/app" && NODE_ENV=production HOSTNAME=127.0.0.1 PORT=$port exec node server.js) >> "$WORK/served" 2>&1 & servers+=($!)
  at=http://127.0.0.1:$port
  for _ in $(seq 60); do curl -fsS "$at/" >/dev/null 2>&1 && return 0; sleep 1; done; cat "$WORK/served"; return 1
}
# Sends a form as a browser does: every hidden field of the page that was open, to the other server.
send() { # page form address; prints the status and where it goes
  python3 - "$@" <<'PY'
import html, re, subprocess, sys
page, form, at = sys.argv[1:]
body = re.search(r'<form[^>]*id="%s".*?</form>' % form, open(page).read(), re.S)[0]
fields = [(html.unescape(n), html.unescape(v)) for n, v in re.findall(r'<input type="hidden" name="([^"]*)"(?: value="([^"]*)")?', body)]
assert fields, body
args = [a for n, v in fields + [("said", "hello")] for a in ("--form-string", f"{n}={v}")]
print(subprocess.run(["curl", "-s", "-o", "/dev/null", "-w", "%{http_code} %{redirect_url}", *args, at + "/"], capture_output=True, text=True).stdout)
PY
}
taken() { local r; r=$(send "$1" "$2" "$3"); echo "$r"; [[ $r == "303 "*"/done?said=hello$4" ]]; }
lost() { local r; r=$(send "$1" plain "$2"); echo "$r"; [[ $r != 303* ]]; }

serve one "$one"; a=$at; serve two "$two"; b=$at
curl -fsS "$a/" > "$WORK/one.html"; curl -fsS "$b/" > "$WORK/two.html"
check "they are two versions" sh -c "grep -q 'version one' '$WORK/one.html' && grep -q 'version two' '$WORK/two.html'"
check "a form of the old one is taken by the new one" taken "$WORK/one.html" plain "$b" ""
check "with what it carries inside" taken "$WORK/one.html" carry "$b" "&inside=carried"
check "and of the new one by the old one, for a step back" taken "$WORK/two.html" carry "$a" "&inside=carried"
serve three "$three"; b=$at; curl -fsS "$b/" > "$WORK/three.html"
check "after a rotation the old form is lost" lost "$WORK/two.html" "$b"
check "and a new one works" taken "$WORK/three.html" carry "$b" "&inside=carried"

# Where the key is.
nowhere() { ! grep -qF -e "$first" -e "$(key)" "$WORK/arguments" "$WORK/log" "$WORK/images-pushed"; }
check "the key is not in an argument, a log or the list of images" nowhere
only() { (cd "$WORK/two" && grep -rlF "$first" .) | sort | tee /dev/stderr | cmp - <(printf '%s\n' ./app/.next/server/server-reference-manifest.{js,json}); }
check "in the image it is only where Next.js reads it" only
silent() { { crane config "$REGISTRY/site:$two" --platform linux/amd64; crane manifest "$REGISTRY/site:$two"; } > "$WORK/config"; ! grep -qF -e "$first" -e SERVER_ACTIONS "$WORK/config"; }
check "and not in its history" silent
touch "$WORK/locked"; check "with the Keychain locked it says so" says "or the Keychain is locked" publish

[ "$fails" = 0 ] || { echo "$fails failed"; exit 1; }
echo "all passed"
