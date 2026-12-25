#!/usr/bin/env bash
# The cases of tools/check-tests-in-ci.sh, each on a small repository made in a scratch directory.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
check=$here/check-tests-in-ci.sh
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
fails=0 n=0
# mk <dir>: CI runs `just test` (-> test-native), `just lint` (compiles only) and `repro test`; one test reached each way.
mk() {
  mkdir -p "$1/.github/workflows" "$1/tests"
  printf 'jobs:\n  t:\n    steps:\n      - run: nix develop --command just test\n      - run: nix develop --command just lint\n      - run: repro test\n      - run: python3 tests/test_direct.py\n' > "$1/.github/workflows/ci.yml"
  printf 'test: test-native\n\ntest-native:\n    nim c -r tests/test_recipe.nim\n\nlint:\n    nim check tests/test_compiled.nim\n\ntest-manual:\n    bash tests/test_manual.sh\n' > "$1/Justfile"
  printf 'let specs = @[\n  Spec(source: "tests/test_repro.nim"),\n  Spec(stem: "test_stem"),\n]\n' > "$1/repro.nim"
  touch "$1/tests/test_direct.py" "$1/tests/test_recipe.nim" "$1/tests/test_repro.nim" "$1/tests/test_stem.nim"
}
case_() { # <name> <want rc> <dir> [text the output must contain]
  local out rc=0
  n=$((n + 1))
  out=$(bash "$check" "$3" 2>&1) || rc=$?
  if [[ $rc != "$2" ]] || { [[ -n ${4:-} ]] && [[ $out != *"$4"* ]]; }; then
    printf 'FAIL %s: rc %s (want %s): %s\n' "$1" "$rc" "$2" "$out"; fails=$((fails + 1))
  else printf 'ok   %s\n' "$1"; fi
}
mk "$scratch/a"; case_ "run by a workflow path, a recipe through a dependency, repro.nim path and stem" 0 "$scratch/a"
mk "$scratch/b"; touch "$scratch/b/tests/test_stray.sh"; case_ "a test named nowhere" 1 "$scratch/b" "tests/test_stray.sh"
mk "$scratch/c"; touch "$scratch/c/tests/test_manual.sh"; case_ "a test only a recipe no workflow runs names" 1 "$scratch/c" "tests/test_manual.sh"
mk "$scratch/d"; touch "$scratch/d/tests/test_compiled.nim"; case_ "a test only compiled (nim check) in a run recipe" 1 "$scratch/d" "tests/test_compiled.nim"
mk "$scratch/e"; sed -i '/repro test/d' "$scratch/e/.github/workflows/ci.yml"; case_ "repro.nim's tests with no workflow running repro test" 1 "$scratch/e" "tests/test_repro.nim"
mk "$scratch/f"; printf '      - run: nix develop --command just test-manual\n' >> "$scratch/f/.github/workflows/ci.yml"; touch "$scratch/f/tests/test_manual.sh"; case_ "the manual recipe once a workflow runs it" 0 "$scratch/f"
mk "$scratch/g"; printf '      # nix develop --command just test-manual\n      - run: true  # bash tests/test_manual.sh\n' >> "$scratch/g/.github/workflows/ci.yml"; touch "$scratch/g/tests/test_manual.sh"; case_ "a path or a just name only in a workflow comment" 1 "$scratch/g" "tests/test_manual.sh"
mk "$scratch/h"; printf '      - run: python3 tests/test_direct.py.orig\n' >> "$scratch/h/.github/workflows/ci.yml"; sed -i 's|python3 tests/test_direct.py$|true|' "$scratch/h/.github/workflows/ci.yml"; case_ "a prefix of another path" 1 "$scratch/h" "tests/test_direct.py"
mk "$scratch/i"; touch "$scratch/i/tests/test_live.nim"; printf '\n# ci-excluded: tests/test_live.nim — needs an outside harness\n' >> "$scratch/i/Justfile"; case_ "an exclusion with its reason" 0 "$scratch/i"
mk "$scratch/j"; touch "$scratch/j/tests/test_live.nim"; printf '\n# ci-excluded: tests/test_live.nim — \n' >> "$scratch/j/Justfile"; case_ "an exclusion without a reason" 1 "$scratch/j" "without a reason"
mk "$scratch/k"; printf '\n# ci-excluded: tests/test_gone.nim — was removed\n' >> "$scratch/k/Justfile"; case_ "an exclusion of a file that does not exist" 1 "$scratch/k" "no such file"
[[ $fails == 0 ]] || { echo "$fails of $n case(s) failed"; exit 1; }
echo "all $n cases pass"
