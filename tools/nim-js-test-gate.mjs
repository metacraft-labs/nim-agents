// nim-js-test-gate.mjs -- run one `nim js -d:nodejs` test module under node
// and judge it by its log as well as by its exit status.
//
// Usage: node tools/nim-js-test-gate.mjs <compiled-test.js> [args...]
//
// WHY. Nim's `unittest` on the JS back-end is only as strict as the emitted
// program: a module compiled without `-d:nodejs` turns the failing
// `quit(1)` into a no-op and exits 0 after printing `[FAILED]`, and a module
// whose suites are all compiled out (a `when not defined(js)` around the
// whole body) exits 0 having run nothing. Keying on the exit status alone
// passes both. This gate fails the run when
//   1. the log carries a failure sentinel (`[FAILED]`, `[ABORTED]`,
//      `AssertionDefect`, ...), whatever the exit status;
//   2. node exits non-zero;
//   3. the log has no `[OK]` line, i.e. no test passed.
// The rules are the ones `tools/nim-js-test-gate.sh` applies; that script
// compiles a module and hands the output to this file, so both entry points
// (the `just test-js` recipe and the `repro test` graph's JS execute edges)
// judge a run the same way.
//
// The test runs as a child of the same node binary (`process.execPath`), so
// the gate needs nothing beyond the interpreter it already runs in. The
// child's output is copied through as it arrives, so a hung test is visible.

import { spawn } from "node:child_process";

const FAILURE_SENTINEL =
  /\[(FAILED|ABORTED)\]|AssertionDefect|Check failed|Test failed|FAILED:/;
const PASS_SENTINEL = /\[OK\]/;

const [script, ...rest] = process.argv.slice(2);
if (!script) {
  process.stderr.write(
    "usage: node nim-js-test-gate.mjs <test.js> [args...]\n",
  );
  process.exit(2);
}

const child = spawn(process.execPath, [script, ...rest], {
  stdio: ["inherit", "pipe", "pipe"],
});

let log = "";
child.stdout.on("data", (chunk) => {
  log += chunk.toString();
  process.stdout.write(chunk);
});
child.stderr.on("data", (chunk) => {
  log += chunk.toString();
  process.stderr.write(chunk);
});

child.on("error", (err) => {
  process.stderr.write(
    `nim_js_test_gate_failed: cannot start node: ${err.message}\n`,
  );
  process.exit(1);
});

child.on("close", (code, signal) => {
  if (FAILURE_SENTINEL.test(log)) {
    process.stderr.write(
      "nim_js_test_gate_failed: failing unittest sentinel found\n",
    );
    process.exit(1);
  }
  if (signal !== null) {
    process.stderr.write(`nim_js_test_gate_failed: node killed by ${signal}\n`);
    process.exit(1);
  }
  if (code !== 0) {
    process.stderr.write(`nim_js_test_gate_failed: node exited with ${code}\n`);
    process.exit(code);
  }
  if (!PASS_SENTINEL.test(log)) {
    process.stderr.write(
      "nim_js_test_gate_failed: no passing unittest sentinel found\n",
    );
    process.exit(1);
  }
  process.stdout.write("nim_js_test_gate_ok\n");
});
