#!/usr/bin/env bash
# Builds the image of a platform repository, pushes it and proposes its pin in
# 00b5e2/infra. The shared container workflow runs it on every merge to main; by hand it
# does the same through `ssh 00b5e2`, where the registry password stays.
#
#   push-image.sh [options] [repository folder]
#
#   --image <name>       name in the registry; the repository's by default
#   --dockerfile <path>  Dockerfile by default
#   --context <path>     . by default
#   --build-only         neither push nor pin
#   --commit <commit>    that commit instead of origin/main; only with --build-only
#   --no-pin             push without proposing the pin
#
# By hand it builds origin/main from a clean copy, never what is in the folder.
#
# In CI (RELEASE_VIA=here): docker is logged in to the registry, IMAGE_COMMIT is the
# commit, CACHE_FLAGS go to buildx and INFRA_DEPLOY_KEY can push branches to infra.
set -euo pipefail
VIA=${RELEASE_VIA:-ssh}
MACHINE=${RELEASE_MACHINE:-00b5e2}
REGISTRY=${REGISTRY:-00b5e2.taila150ab.ts.net:5000}
INFRA=${INFRA_REPO:-git@github.com:00b5e2/infra.git}
image=""; dockerfile=Dockerfile; context=.; push=1; pin=1; repo=.; only=""
while [ $# -gt 0 ]; do
  case "$1" in
    --image) image=$2; shift ;; --dockerfile) dockerfile=$2; shift ;; --context) context=$2; shift ;;
    --commit) only=$2; shift ;; --build-only) push=0; pin=0 ;; --no-pin) pin=0 ;;
    -*) awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0"; exit 2 ;;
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

# Production is amd64. This builder carries its own emulator, so a laptop with another
# processor needs nothing installed.
if [ "$VIA" = ssh ] && [ -z "${BUILDX_BUILDER:-}" ]; then
  export BUILDX_BUILDER=images-00b5e2
  docker buildx inspect "$BUILDX_BUILDER" >/dev/null 2>&1 || docker buildx create --name "$BUILDX_BUILDER" >/dev/null
fi

build() { # buildx output
  # shellcheck disable=SC2086 # CACHE_FLAGS is a list of flags
  docker buildx build --platform linux/amd64 --provenance=false --sbom=false \
    --label "org.opencontainers.image.source=https://github.com/$slug" \
    --label "org.opencontainers.image.revision=$commit" \
    ${CACHE_FLAGS:-} -f "$dockerfile" -t "$ref" --metadata-file "$work/meta.json" --output "$1" "$context" >&2
}

if [ "$push" = 0 ]; then build type=cacheonly; say "built $image at $commit"; exit 0; fi
if [ "$VIA" = here ]; then
  build type=image,oci-mediatypes=true,push=true
  digest=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["containerimage.digest"])' "$work/meta.json")
else
  build "type=oci,oci-mediatypes=true,dest=$work/image.tar"
  remote=$(cat <<'REMOTE'
set -euo pipefail
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir "$work/image"; mkdir -m 700 "$work/docker"; tar -x -C "$work/image"
user=ci; if sudo test -f /etc/00b5e2/registry-release-password; then user=release; fi
auth=$(sudo cat "/etc/00b5e2/registry-$user-password" | tr -d '\n' | sed "s/^/$user:/" | base64 -w0)
(umask 077; printf '{"auths":{"%s":{"auth":"%s"}}}' "${1%%/*}" "$auth" > "$work/docker/config.json")
DOCKER_CONFIG=$work/docker crane push "$work/image" "$1" >/dev/null
DOCKER_CONFIG=$work/docker crane digest "$1"
REMOTE
)
  # shellcheck disable=SC2029 # quoted here on purpose
  digest=$(ssh "$MACHINE" "bash -c $(printf '%q' "$remote") push $(printf '%q' "$ref")" < "$work/image.tar")
fi
[[ $digest =~ ^sha256:[0-9a-f]{64}$ ]] || { say "no digest came back: $digest"; exit 1; }
say "pushed $ref@$digest"
echo "$ref@$digest"
[ -z "${GITHUB_OUTPUT:-}" ] || { echo "image=$ref"; echo "digest=$digest"; } >> "$GITHUB_OUTPUT"
[ "$pin" = 1 ] || exit 0

short=${commit:0:12}
if [ "$VIA" = here ]; then
  # CI only says which image: a branch with a name and no commit of its own. The workflow
  # "image" of infra does the rest with its own token.
  if [ -z "${INFRA_DEPLOY_KEY:-}" ]; then
    echo "::warning::INFRA_DEPLOY_KEY is not set, so nobody proposed the pin. In infra: scripts/pin-image.sh $image $commit $digest"
    exit 0
  fi
  (umask 077; printf '%s\n' "$INFRA_DEPLOY_KEY" > "$work/key")
  echo "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" > "$work/known"
  export GIT_SSH_COMMAND="ssh -i $work/key -o IdentitiesOnly=yes -o UserKnownHostsFile=$work/known"
  git clone -q --depth 1 --branch main "$INFRA" "$work/infra"
  git -C "$work/infra" push -q origin "HEAD:refs/heads/image/$image/$commit/${digest#sha256:}"
  say "told infra"; exit 0
fi

git clone -q --depth 1 --branch main "$INFRA" "$work/infra"; cd "$work/infra"
./scripts/pin-image.sh "$image" "$commit" "$digest" >/dev/null
if git diff --quiet; then say "infra already runs $commit"; exit 0; fi
git switch -q -c "pin/$image-$short"
git commit -qam "chore($image): run $short" -m "$digest"
git push -q origin "pin/$image-$short"
gh pr create -R 00b5e2/infra --base main --head "pin/$image-$short" --title "chore($image): run $short" \
  --label "type: chore" --label "size: S" --label "area: ci" --body "A new image of \`$image\`, built from its main.

Roll back: \`scripts/publish.sh rollback\`.

Part of 00b5e2/infra#149"
