#!/usr/bin/env bash
# nim-js-test-gate.sh -- compile one test module with `nim js -d:nodejs` and
# run it through tools/nim-js-test-gate.mjs, which fails the run on a failure
# sentinel in its log, a non-zero exit, or a log with no `[OK]` line.
#
# Usage: bash tools/nim-js-test-gate.sh <nim flags...> tests/<module>.nim
#
# `-d:nodejs` is what `nim js -r` defines: without it a failing unittest's
# `quit(1)` is a no-op in the emitted JS. The judging rules live in the .mjs
# file only, so this recipe path (`just test-js`) and the `repro test` graph's
# JS execute edges, which call the .mjs file on the graph's own compile,
# apply the same rules.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
out_dir="$(mktemp -d)"
trap 'rm -rf "$out_dir"' EXIT

# The flags come first and the module last, so `--out:` must precede "$@":
# anything after the module would be passed to the program, not the compiler.
nim js -d:nodejs --out:"$out_dir/test.js" "$@"
node "$here/nim-js-test-gate.mjs" "$out_dir/test.js"
