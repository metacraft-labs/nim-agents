#!/usr/bin/env bash
# This repository's CI reads only public repositories, so no workflow mints or passes a GitHub App token: no
# actions/create-github-app-token step, no App id or private key, and no gh-token or app-id input to an action. Nix gets
# the workflow's own GITHUB_TOKEN, which needs none of these.
# Usage: tools/check-no-app-token.sh [repository root]. Exit: 0 none found; 1 otherwise (each finding printed).
set -euo pipefail
root=${1:-.}
shopt -s nullglob
bad=0
for f in "$root"/.github/workflows/*.yml "$root"/.github/workflows/*.yaml; do
  n=0
  while IFS= read -r line || [[ -n $line ]]; do
    n=$((n + 1))
    code=${line%%#*}
    if [[ $code =~ actions/create-github-app-token|CI_TOKEN_PROVIDER_|CI_CLONE_APP_|^[[:space:]]*(gh-token|app-id|app-private-key|private-key):[[:space:]] ]]; then
      printf '%s:%d: an App token in CI: %s\n' "${f#"$root"/}" "$n" "$(sed 's/^[[:space:]]*//' <<<"$code")"
      bad=1
    fi
  done < "$f"
done
exit "$bad"
