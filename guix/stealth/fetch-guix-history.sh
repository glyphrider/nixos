#!/usr/bin/env bash
# Fetch Guix's master and keyring branches from Savannah in small steps:
# a single full-history fetch times out server-side (HTTP 500 after 2 min).
set -u
repo=${1:?usage: fetch-guix-history.sh <bare-repo-dir> [step]}
url=https://https.git.savannah.gnu.org/git/guix.git
step=${2:-2000}
refs=(+refs/heads/master:refs/heads/master +refs/heads/keyring:refs/heads/keyring)

[ -d "$repo" ] || git init -q --bare "$repo"
retry() { for i in 1 2 3 4 5; do "$@" && return 0; echo "retry $i: $*"; sleep 10; done; return 1; }

if [ ! -f "$repo/HEAD" ] || ! git -C "$repo" rev-parse -q --verify master >/dev/null; then
  retry git -C "$repo" fetch -q --depth=1 "$url" "${refs[@]}" || exit 1
fi
while [ "$(git -C "$repo" rev-parse --is-shallow-repository)" = true ]; do
  retry git -C "$repo" fetch -q --deepen="$step" "$url" "${refs[@]}" || exit 1
  echo "$(date +%T) commits: $(git -C "$repo" rev-list --count master)"
done
git -C "$repo" symbolic-ref HEAD refs/heads/master
echo "done: $(git -C "$repo" rev-list --count master) commits; keyring $(git -C "$repo" rev-parse --short keyring)"
