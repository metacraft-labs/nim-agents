#!/usr/bin/env bash
# Every test file directly under tests/ (tests/test_*) is NAMED by something CI runs. A text check: it catches a test
# that no workflow, repro.nim entry or CI-run recipe mentions at all; it does not prove that a step really executes it.
#
# A file tests/<name> counts when, comments (` #...`) left out, one of these holds:
#   - a workflow file under .github/workflows names its path anywhere (a step's run:, but also a name: or a path filter);
#   - a workflow names `repro test` and repro.nim names its path or its stem (`stem: "<stem>"`, any extension);
#   - a workflow names `just <recipe>`, and the body of that recipe, or of a recipe it depends on (the names after the
#     `:` of its header, followed transitively), names its path on a line that does not start with `nim check`.
# A path matches only as a whole token: tests/test_a.nim does not match inside tests/test_a.nim.orig (nor ./tests/...).
# A test no CI job can run (it needs a harness or hardware CI does not have) is listed in the Justfile as
#   # ci-excluded: tests/<name> — <the reason>
# with a non-empty reason; an exclusion naming a file that does not exist is refused.
# Usage: tools/check-tests-in-ci.sh [repository root]. Exit: 0 every test file is named or excluded; 1 otherwise.
set -euo pipefail
root=${1:-.}
shopt -s nullglob
# strip_hash: drop a `#` comment (a line starting with it, or ` #` after code); YAML, just and Nim share the form.
strip_hash() { sed -E 's/^[[:space:]]*#.*$//; s/[[:space:]]+#.*$//'; }
wf=$(cat "$root"/.github/workflows/*.yml "$root"/.github/workflows/*.yaml 2> /dev/null | strip_hash || true)
# has_path <text> <path>: the path as a whole token
has_path() { grep -qE "(^|[^A-Za-z0-9_./-])${2//./\\.}([^A-Za-z0-9_./-]|$)" <<< "$1"; }

declare -A deps body
cur=
while IFS= read -r line || [[ -n $line ]]; do
  if [[ $line =~ ^@?([a-z_][a-z0-9_-]*)([[:space:]][^:=]*)?:([^=].*)?$ ]]; then
    cur=${BASH_REMATCH[1]}
    d=${BASH_REMATCH[3]%%#*}
    deps[$cur]=$d
    body[$cur]=
  elif [[ -n $cur && $line =~ ^[[:space:]]+[^[:space:]] ]]; then
    body[$cur]+=$line$'\n'
  elif [[ -n $line ]]; then
    cur=
  fi
done < "$root/Justfile"

declare -A reached
todo=$(grep -oE '(^|[^A-Za-z0-9_-])just[[:space:]]+[a-z][a-z0-9_-]*' <<< "$wf" | awk '{print $NF}' || true)
while [[ -n ${todo//[[:space:]]/} ]]; do
  next=
  for r in $todo; do
    [[ -n ${reached[$r]:-} || -z ${deps[$r]+x} ]] && continue
    reached[$r]=1
    next+=" ${deps[$r]}"
  done
  todo=$next
done
run_text=
for r in "${!reached[@]}"; do
  run_text+=$(grep -vE '^[[:space:]]*nim[[:space:]]+check\b' <<< "${body[$r]}" | strip_hash || true)$'\n'
done

repro_text=
if grep -qE '(^|[^A-Za-z0-9_-])repro[[:space:]]+test\b' <<< "$wf" && [[ -f $root/repro.nim ]]; then
  repro_text=$(strip_hash < "$root/repro.nim")
fi

# exclusions: `# ci-excluded: tests/<name> — <reason>` (an em dash or `--`), reason non-empty
declare -A excluded
bad=0
while IFS= read -r line; do
  [[ $line =~ ^#[[:space:]]*ci-excluded:[[:space:]]*(tests/[^[:space:]]+)[[:space:]]+(—|--)[[:space:]]*(.*)$ ]] || continue
  p=${BASH_REMATCH[1]} why=${BASH_REMATCH[3]}
  if [[ -z ${why//[[:space:]]/} ]]; then printf '%s: ci-excluded without a reason\n' "$p"; bad=1; continue; fi
  if [[ ! -f $root/$p ]]; then printf '%s: ci-excluded, but no such file\n' "$p"; bad=1; continue; fi
  excluded[$p]=1
done < "$root/Justfile"

for f in "$root"/tests/test_*; do
  [[ -f $f ]] || continue
  name=${f##*/}
  path=tests/$name
  stem=${name%.*}
  [[ -n ${excluded[$path]:-} ]] && continue
  has_path "$wf" "$path" && continue
  if [[ -n $repro_text ]]; then
    has_path "$repro_text" "$path" && continue
    grep -qE "stem:[[:space:]]*\"$stem\"" <<< "$repro_text" && continue
  fi
  has_path "$run_text" "$path" && continue
  printf '%s: no CI job runs it (name it in a workflow step, in repro.nim for `repro test`, or in a recipe a workflow runs; or list it as ci-excluded with the reason)\n' "$path"
  bad=1
done
exit "$bad"
