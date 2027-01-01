#!/usr/bin/env bash
# Builds the image of a platform repository, pushes it and prints the command that
# proposes it in 00b5e2/infra, to run there with your own gh session. The shared container
# workflow runs it on every merge to main; by hand it does the same through `ssh 00b5e2`,
# where the registry password stays.
#
#   push-image.sh [options] [repository folder]
#
#   --image <name>       name in the registry; the repository's by default
#   --dockerfile <path>  Dockerfile by default
#   --context <path>     . by default
#   --build-only         do not push
#   --commit <commit>    that commit instead of origin/main; only with --build-only
#
# By hand it builds origin/main from a clean copy, never what is in the folder, and the
# control machine writes down what was pushed, in /var/lib/00b5e2/images-pushed. That is
# what infra looks at, as it looks at the log of the run when CI pushed it: the password of
# the registry, that every repository with images has, cannot write there.
#
# A Next.js site also needs its key for the server actions: see scripts/site-key.sh. It is in
# the Keychain, or in SERVER_ACTIONS_KEY in CI. Without it nothing is pushed; --build-only
# makes one up, because that image goes nowhere.
#
# In CI (RELEASE_VIA=here): docker is logged in to the registry, IMAGE_COMMIT is the
# commit and CACHE_FLAGS go to buildx. It holds nothing that can write to infra.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
VIA=${RELEASE_VIA:-ssh}
MACHINE=${RELEASE_MACHINE:-00b5e2}
REGISTRY=${REGISTRY:-00b5e2.taila150ab.ts.net:5000}
image=""; dockerfile=Dockerfile; context=.; push=1; repo=.; only=""
usage() { awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0"; }
while [ $# -gt 0 ]; do
  case "$1" in
    --image | --dockerfile | --context | --commit) [ $# -gt 1 ] || { echo "push-image.sh: $1 needs a value" >&2; exit 2; } ;;
  esac
  case "$1" in
    --image) image=$2; shift ;; --dockerfile) dockerfile=$2; shift ;; --context) context=$2; shift ;;
    --commit) only=$2; shift ;; --build-only) push=0 ;;
    -h | --help) usage; exit 0 ;;
    -*) usage >&2; echo "push-image.sh: there is no option $1" >&2; exit 2 ;;
    *) repo=$1 ;;
  esac; shift
done
say() { echo "image: $*" >&2; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

cd "$repo"
slug=$(git remote get-url origin | sed -E 's#(\.git)?$##; s#.*[/:]([^/]+/[^/]+)$#\1#')
image=${image:-${slug#*/}}
if [ "$VIA" = here ]; then
  commit=${IMAGE_COMMIT:?}
else
  if [ -n "$only" ]; then
    [ "$push" = 0 ] || { say "--commit needs --build-only: only main is pushed"; exit 2; }
    commit=$(git rev-parse "$only")
  else
    git fetch -q origin main; commit=$(git rev-parse origin/main)
  fi
  mkdir "$work/src"; git archive --format=tar "$commit" | tar -x -C "$work/src"; cd "$work/src"
fi
ref=$REGISTRY/$image:$commit

# Nothing goes out while a surface lacks something that another one has (docs/parity.md).
# PARITY_SKIP="why" is for a repair that cannot wait. CI cannot read the other repositories.
if [ "$push" = 1 ] && [ "$VIA" = ssh ] && [ -f surface.json ]; then
  if [ -n "${PARITY_SKIP:-}" ]; then say "without comparing the surfaces: $PARITY_SKIP"
  else "$here/parity.py" >&2 || { say "the surfaces cannot do the same, so nothing was built"; exit 1; }; fi
fi

# Production is amd64. This builder carries its own emulator, so a laptop with another
# processor needs nothing installed.
if [ "$VIA" = ssh ] && [ -z "${BUILDX_BUILDER:-}" ]; then
  export BUILDX_BUILDER=images-00b5e2
  docker buildx inspect "$BUILDX_BUILDER" >/dev/null 2>&1 || docker buildx create --name "$BUILDX_BUILDER" >/dev/null 2>&1 \
    || docker buildx inspect "$BUILDX_BUILDER" >/dev/null   # somebody else made it just now
fi

# The key goes to the build as a secret, by the environment of one command: not in its
# arguments, in a file or in a log. Docker does not look at secrets to decide what it has
# built already, so the fingerprint goes too, as an argument: without it, a build with
# another key would be taken from the cache.
cache=${CACHE_FLAGS:-}; site=(); key=""
if grep -q 'id=server-actions-key' "$dockerfile"; then
  { set +x; } 2>/dev/null
  grep -q '^ARG SERVER_ACTIONS_FINGERPRINT' "$dockerfile" || { say "$dockerfile takes the key and has no ARG SERVER_ACTIONS_FINGERPRINT before it, so an old build could be used again"; exit 1; }
  if [ "$push" = 0 ]; then key=$(openssl rand -base64 32); say "with a key made up for this build"
  elif [ "$VIA" = here ]; then
    key=${SERVER_ACTIONS_KEY:-}
    [ -n "$key" ] || { say "${slug#*/} has no key for its server actions: the secret SERVER_ACTIONS_KEY of the repository is missing. Nothing was built"; exit 1; }
  else
    key=$("$here/site-key.sh" read "${slug#*/}") || { say "nothing was built"; exit 1; }
  fi
  [[ $key =~ ^[A-Za-z0-9+/]{43}=$ ]] || { say "the key of ${slug#*/} is not 32 bytes in base64. Nothing was built"; exit 1; }
  fingerprint=$(printf %s "$key" | openssl dgst -sha256 -r | cut -c1-12)
  [ "$push" = 0 ] || say "with the key $fingerprint of ${slug#*/}"
  # shellcheck disable=SC2054 # one argument with a comma
  site=(--secret id=server-actions-key,env=SERVER_ACTIONS_KEY --build-arg "SERVER_ACTIONS_FINGERPRINT=$fingerprint")
  # The layers of the build have the key, and that cache is read by any run of the repository.
  cache=$(sed -E 's/--cache-to[= ][^ ]+//g' <<<"$cache")
fi

# The image carries where it came from: commit, base images, builder. mode=min on purpose:
# max also writes the values of the build arguments and the Dockerfile. With it the digest
# is that of an index with the amd64 image and its attestation.
build() { # buildx output
  # shellcheck disable=SC2086 # it is a list of flags
  SERVER_ACTIONS_KEY=$key docker buildx build --platform linux/amd64 --provenance=mode=min --sbom=false \
    --label "org.opencontainers.image.source=https://github.com/$slug" \
    --label "org.opencontainers.image.revision=$commit" \
    ${site[@]+"${site[@]}"} $cache -f "$dockerfile" -t "$ref" --metadata-file "$work/meta.json" --output "$1" "$context" >&2
}

if [ "$push" = 0 ]; then build type=cacheonly; say "built $image at $commit"; exit 0; fi
# The digest is the one of what was built here, never what the tag says afterwards.
built() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["containerimage.digest"])' "$work/meta.json"; }
if [ "$VIA" = here ]; then
  build type=image,oci-mediatypes=true,push=true
  digest=$(built)
else
  build "type=oci,oci-mediatypes=true,dest=$work/image.tar"
  digest=$(built)
  remote=$(cat <<'REMOTE'
set -euo pipefail
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir "$work/image"; mkdir -m 700 "$work/docker"; tar -x -C "$work/image"
user=ci; if sudo test -f /etc/00b5e2/registry-release-password; then user=release; fi
auth=$(sudo cat "/etc/00b5e2/registry-$user-password" | tr -d '\n' | sed "s/^/$user:/" | base64 -w0)
(umask 077; printf '{"auths":{"%s":{"auth":"%s"}}}' "${1%%/*}" "$auth" > "$work/docker/config.json")
DOCKER_CONFIG=$work/docker crane push "$work/image" "$1" >/dev/null
DOCKER_CONFIG=$work/docker crane digest "${1%:*}@$2" >/dev/null
line="$3 ${1##*:} $2 $(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf '%s\n' "$line" | sudo tee -a /var/lib/00b5e2/images-pushed >/dev/null
sudo grep -qxF "$line" /var/lib/00b5e2/images-pushed
REMOTE
)
  # shellcheck disable=SC2029 # quoted here on purpose
  ssh "$MACHINE" "bash -c $(printf '%q' "$remote") push $(printf '%q ' "$ref" "$digest" "$image")" < "$work/image.tar" \
    || { say "not pushed, or not written down; run it again"; exit 1; }
fi
[[ $digest =~ ^sha256:[0-9a-f]{64}$ ]] || { say "no digest: $digest"; exit 1; }
say "pushed $ref@$digest"
echo "$ref@$digest"
[ -z "${GITHUB_OUTPUT:-}" ] || { echo "image=$ref"; echo "digest=$digest"; } >> "$GITHUB_OUTPUT"
say "to put it in production, in a checkout of 00b5e2/infra:"
echo "scripts/propose-pin.sh $image $commit $digest"
