#!/usr/bin/env bash
# The key of the server actions of a Next.js site (dash, login, landing, admin). Next.js
# makes the names of the actions from it, so with the same key in every release a form that
# was open is taken by the next version. push-image.sh gives it to the build.
#
#   site-key.sh make <site>...     make the key of each site, once; it never replaces one
#   site-key.sh check <site>...    say whether it is there, with its fingerprint
#   site-key.sh rotate <site>      replace it: what is open at the next release is lost once
#
# It lives in the Keychain: account 00b5e2, server-actions-key-<site>. This never shows it.
# The README says when to rotate it, and what it opens.
set -euo pipefail
{ set +x; } 2>/dev/null
usage() { awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0" >&2; exit 2; }
say() { echo "key: $*" >&2; }
[ $# -ge 2 ] || usage
what=$1; shift
command -v security >/dev/null || { say "there is no Keychain on this computer"; exit 1; }

get() { security find-generic-password -a 00b5e2 -s "server-actions-key-$1" -w 2>/dev/null; }
fingerprint() { printf %s "$1" | openssl dgst -sha256 -r | cut -c1-12; }
# By the input of security, never by its arguments, which any program of the computer can read.
put() { # site; replaces what there is
  local new; new=$(openssl rand -base64 32)
  printf 'add-generic-password -U -a 00b5e2 -s server-actions-key-%s -w %s\n' "$1" "$new" | security -i >/dev/null 2>&1 || true
  [ "$(get "$1")" = "$new" ] || { say "the Keychain did not keep the key of $1. Is it locked?"; exit 1; }
  say "$1 has a new key, $(fingerprint "$new")"
}

[ "$what" != rotate ] || [ $# = 1 ] || usage
for site in "$@"; do
  [[ $site =~ ^[a-z][a-z0-9-]*$ ]] || { say "$site is not the name of a site"; exit 2; }
  key=$(get "$site") || key=""
  case "$what" in
    make) if [ -n "$key" ]; then say "$site has one already, $(fingerprint "$key")"; else put "$site"; fi ;;
    rotate) [ -n "$key" ] || { say "$site has none; make it with: site-key.sh make $site"; exit 1; }; put "$site" ;;
    check) [ -n "$key" ] || { say "$site has none; make it with: site-key.sh make $site"; exit 1; }; say "$site has its key, $(fingerprint "$key")" ;;
    # Only for push-image.sh: it refuses to write to a terminal.
    read) [ ! -t 1 ] || { say "the key is not shown"; exit 2; }
      [ -n "$key" ] || { say "$site has no key for its server actions, or the Keychain is locked. Make it once with: scripts/site-key.sh make $site"; exit 1; }
      printf %s "$key" ;;
    *) usage ;;
  esac
done
