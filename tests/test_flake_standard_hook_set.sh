#!/usr/bin/env bash
# The flake's git hooks are the named MCL standard hook set
# (`mcl-standard-hooks`, devops-modules' `git-hooks/standard-hooks.nix`) plus
# this repository's own hooks, not a hand-picked list.
#
# The set is adopted BY NAME: flake.nix imports `standard-hooks.nix` from a
# pinned devops-modules source and merges `check-merge-conflicts` and
# `just lint` into it, so the set's membership comes from that file. A flake
# that enumerated a few hooks of its own (as this one once did: large files,
# merge conflicts and `just lint` only) fails here.
#
# Asserted, on the flake's `checks.<system>.pre-commit`:
#  - every member of the named set is enabled, and so are
#    `check-merge-conflicts` and `lint`;
#  - the set's own defaults hold: added files are capped at 1024 KB, at
#    pre-commit only;
#  - the `.ct` ban runs the set's own helper (`ban_added_paths.py`), which
#    exists: the set is imported with its own source tree as `src`, not this
#    repository's;
#  - `lint` runs `just lint` with `just` and `nim` among its packages, so the
#    Nix check sandbox has the tools the recipe calls;
#  - the generated pre-commit configuration lists every one of those hooks.
#
#   bash tests/test_flake_standard_hook_set.sh [extra nix flags...]
#
# Extra arguments go to every `nix` call, e.g. `--override-input` flags where
# `github:` inputs cannot be fetched.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }

# The members of `mcl-standard-hooks` at the pinned devops-modules revision.
standard=(
  check-added-large-files
  ban-added-ct-recordings
  end-of-file-fixer
  editorconfig-checker
  nixfmt
  terraform-format
  prettier
)
own=(check-merge-conflicts lint)

system="$(nix eval --impure --raw --expr builtins.currentSystem)"
check="$REPO#checks.$system.pre-commit"
nix_eval() { nix eval --no-write-lock-file "$@" ${NIX_EXTRA_ARGS[@]+"${NIX_EXTRA_ARGS[@]}"}; }
NIX_EXTRA_ARGS=("$@")

enabled="$(nix_eval --raw "$check.config.hooks" \
  --apply 'hs: builtins.concatStringsSep " " (builtins.filter (n: hs.${n}.enable) (builtins.attrNames hs))')" \
  || fail "could not evaluate the flake's pre-commit hooks"
echo "enabled hooks: $enabled"
for id in "${standard[@]}" "${own[@]}"; do
  [[ " $enabled " == *" $id "* ]] || fail "hook '$id' is not enabled; the flake does not adopt the named standard hook set"
done

large="$(nix_eval --json "$check.config.hooks.check-added-large-files" \
  --apply 'h: { inherit (h) args stages; }')"
[ "$large" = '{"args":["--maxkb=1024"],"stages":["pre-commit"]}' ] \
  || fail "check-added-large-files is not the standard set's (1024 KB, pre-commit only): $large"

ban_entry="$(nix_eval --raw "$check.config.hooks.ban-added-ct-recordings.entry")"
helper="$(grep -o '[^ ]*/git-hooks/mcl_git_hooks/ban_added_paths\.py' <<<"$ban_entry" || true)"
[ -n "$helper" ] && [ -f "$helper" ] \
  || fail "the .ct ban does not run the standard set's own helper: $ban_entry"

lint="$(nix_eval --raw "$check.config.hooks.lint" \
  --apply 'h: h.entry + " | " + builtins.concatStringsSep " " (map (p: p.meta.mainProgram or p.pname or p.name) h.extraPackages)')"
[[ "$lint" == "just lint | "* ]] || fail "the lint hook does not run 'just lint': $lint"
for tool in just nim; do
  [[ " ${lint#*| } " == *" $tool "* ]] || fail "the lint hook's packages lack '$tool': $lint"
done

config="$(nix build --no-write-lock-file --no-link --print-out-paths "$check.config.configFile" \
  ${NIX_EXTRA_ARGS[@]+"${NIX_EXTRA_ARGS[@]}"})" \
  || fail "could not build the generated pre-commit configuration"
# JSON behind a `#` comment header.
generated="$(python3 -c '
import json, sys
text = "".join(l for l in open(sys.argv[1]) if not l.startswith("#"))
print(" ".join(h["id"] for r in json.loads(text)["repos"] for h in r["hooks"]))
' "$config")" || fail "could not read the generated configuration $config"
echo "generated configuration hooks: $generated"
for id in "${standard[@]}" "${own[@]}"; do
  [[ " $generated " == *" $id "* ]] || fail "the generated configuration $config lists no hook '$id'"
done

echo "PASS: the flake's hooks are the named standard set plus check-merge-conflicts and just lint"
