// test_nim_js_test_gate.mjs -- the JS test gate judges a run by its log, not
// only by node's exit status.
//
// Usage: node tests/test_nim_js_test_gate.mjs   (exit 0 = every case passed)
//
// tools/nim-js-test-gate.mjs is the judge of every JS test run: the
// `repro test` graph's JS execute edges and `just test-js` both go through it.
// This file runs the real gate, under the real node, over small programs that
// print what a Nim `unittest` run prints, and checks the gate's verdict:
//
//   * a passing run (`[OK]`, exit 0)                   -> exit 0
//   * a `[FAILED]` line although node exits 0           -> exit 1
//     (what a module built without -d:nodejs does)
//   * no `[OK]` line at all, exit 0                     -> exit 1
//     (a module whose suites compiled out on JS)
//   * an `AssertionDefect` on stderr                    -> exit 1
//   * a non-zero exit with an `[OK]` line               -> that exit status
//
// No mocks: the programs are real node scripts run by the real gate.

import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const gate = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "tools",
  "nim-js-test-gate.mjs",
);

const cases = [
  { name: "a passing run", body: 'console.log("  [OK] adds");', want: 0 },
  {
    name: "a [FAILED] line with exit 0",
    body: 'console.log("  [OK] adds"); console.log("  [FAILED] subtracts");',
    want: 1,
  },
  { name: "no [OK] line", body: 'console.log("nothing ran");', want: 1 },
  {
    name: "an AssertionDefect",
    body: 'console.error("Error: unhandled exception: AssertionDefect"); process.exit(1);',
    want: 1,
  },
  {
    name: "a non-zero exit after [OK]",
    body: 'console.log("  [OK] adds"); process.exit(3);',
    want: 3,
  },
];

const dir = mkdtempSync(join(tmpdir(), "nim-js-test-gate-"));
let failures = 0;
try {
  cases.forEach((c, i) => {
    const script = join(dir, `case${i}.js`);
    writeFileSync(script, c.body + "\n");
    const r = spawnSync(process.execPath, [gate, script], { encoding: "utf8" });
    if (r.status === c.want) {
      console.log(`  ok    ${c.name}: exit ${r.status}`);
    } else {
      failures++;
      console.log(`  FAIL  ${c.name}: exit ${r.status}, wanted ${c.want}`);
      console.log(r.stdout + r.stderr);
    }
  });
} finally {
  rmSync(dir, { recursive: true, force: true });
}

if (failures > 0) {
  console.log(`nim-js-test-gate: ${failures} case(s) failed`);
  process.exit(1);
}
console.log("nim-js-test-gate: PASS");
