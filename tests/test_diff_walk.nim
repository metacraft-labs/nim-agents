## One walk over a unified diff's raw lines (`nim_agents/diff_walk`), native
## and JS: each line's kind and its line numbers in the old and new file, the
## numbers CodeTracer's VCS panel and DeepReview panel show (codetracer-pm
## spec/DeepReview/Agentic-Coding-Integration.md §4.5). A hunk's lines are
## numbered from the starts its `@@ -a,b +c,d @@` header gives, for exactly
## the lines its counts cover; every line outside a hunk -- file headers, git's
## extended headers, the empty string after a trailing newline -- and a hunk
## header itself carry 0 (no number) on both sides. These replace the counts
## from 0 that codetracer-pm issue
## 2026-11-26-agent-workspace-diffs-number-lines-from-zero-not-from-the-hunk
## recorded. Every expectation is written out by hand.

import std/unittest
import nim_agents/diff_walk

const Sample = "--- a/x.nim\n+++ b/x.nim\n@@ -10,3 +10,4 @@ proc f\n keep\n-old\n+new\n+more\n tail\n"

proc row(k: WalkedLineKind; c: string; o, n: int): WalkedLine =
  WalkedLine(kind: k, content: c, oldLine: o, newLine: n)

suite "diff walk":
  test "a hunk's lines are numbered from its header; file headers carry no number":
    check walkDiffLines(Sample) == @[
      row(wlContext, "--- a/x.nim", 0, 0),
      row(wlContext, "+++ b/x.nim", 0, 0),
      row(wlHunk, "@@ -10,3 +10,4 @@ proc f", 0, 0),
      row(wlContext, " keep", 10, 10),
      row(wlRemoved, "-old", 11, 0),
      row(wlAdded, "+new", 0, 11),
      row(wlAdded, "+more", 0, 12),
      row(wlContext, " tail", 12, 13),
      row(wlContext, "", 0, 0)]

  test "a second hunk starts from its own header, not from the first's count":
    let d = "@@ -1 +1 @@\n-a\n+b\n@@ -40 +40 @@\n c\n"
    check walkDiffLines(d) == @[
      row(wlHunk, "@@ -1 +1 @@", 0, 0),
      row(wlRemoved, "-a", 1, 0),
      row(wlAdded, "+b", 0, 1),
      row(wlHunk, "@@ -40 +40 @@", 0, 0),
      row(wlContext, " c", 40, 40),
      row(wlContext, "", 0, 0)]

  test "git's extended headers are not lines of either file":
    let d = "diff --git a/x b/x\nindex 1234567..89abcde 100644\n--- a/x\n+++ b/x\n" &
            "@@ -3,2 +3,2 @@\n-p\n+q\n r\n"
    check walkDiffLines(d) == @[
      row(wlContext, "diff --git a/x b/x", 0, 0),
      row(wlContext, "index 1234567..89abcde 100644", 0, 0),
      row(wlContext, "--- a/x", 0, 0),
      row(wlContext, "+++ b/x", 0, 0),
      row(wlHunk, "@@ -3,2 +3,2 @@", 0, 0),
      row(wlRemoved, "-p", 3, 0),
      row(wlAdded, "+q", 0, 3),
      row(wlContext, " r", 4, 4),
      row(wlContext, "", 0, 0)]

  test "inside a hunk a removed `-- x` (shown `--- x`) is a removed line":
    let d = "@@ -1,2 +1 @@\n--- x\n-y\n+z\n"
    check walkDiffLines(d) == @[
      row(wlHunk, "@@ -1,2 +1 @@", 0, 0),
      row(wlRemoved, "--- x", 1, 0),
      row(wlRemoved, "-y", 2, 0),
      row(wlAdded, "+z", 0, 1),
      row(wlContext, "", 0, 0)]

  test "a no-newline marker carries no number and advances neither side":
    let d = "@@ -1 +1 @@\n-a\n\\ No newline at end of file\n+b\n\\ No newline at end of file\n"
    check walkDiffLines(d) == @[
      row(wlHunk, "@@ -1 +1 @@", 0, 0),
      row(wlRemoved, "-a", 1, 0),
      row(wlContext, "\\ No newline at end of file", 0, 0),
      row(wlAdded, "+b", 0, 1),
      row(wlContext, "\\ No newline at end of file", 0, 0),
      row(wlContext, "", 0, 0)]

  test "an empty line the hunk still counts is a blank context line":
    let d = "@@ -5,3 +5,3 @@\n a\n\n b\n"
    check walkDiffLines(d) == @[
      row(wlHunk, "@@ -5,3 +5,3 @@", 0, 0),
      row(wlContext, " a", 5, 5),
      row(wlContext, "", 6, 6),
      row(wlContext, " b", 7, 7),
      row(wlContext, "", 0, 0)]

  test "a new file's hunk numbers only the new side":
    let d = "--- /dev/null\n+++ b/n\n@@ -0,0 +1,2 @@\n+a\n+b\n"
    check walkDiffLines(d) == @[
      row(wlContext, "--- /dev/null", 0, 0),
      row(wlContext, "+++ b/n", 0, 0),
      row(wlHunk, "@@ -0,0 +1,2 @@", 0, 0),
      row(wlAdded, "+a", 0, 1),
      row(wlAdded, "+b", 0, 2),
      row(wlContext, "", 0, 0)]

  test "lines past a hunk's counts, or after an unreadable header, carry no number":
    check walkDiffLines("@@ -1 +1 @@\n x\n y\n") == @[
      row(wlHunk, "@@ -1 +1 @@", 0, 0),
      row(wlContext, " x", 1, 1),
      row(wlContext, " y", 0, 0),
      row(wlContext, "", 0, 0)]
    check walkDiffLines("@@ bogus @@\n x\n+y\n") == @[
      row(wlHunk, "@@ bogus @@", 0, 0),
      row(wlContext, " x", 0, 0),
      row(wlAdded, "+y", 0, 0),
      row(wlContext, "", 0, 0)]

  test "a line past what one side counts ends the hunk's body":
    # The old side counts one line, so a second context line, which needs
    # both sides, is past it; so is a second removed line.
    check walkDiffLines("@@ -1 +1,2 @@\n x\n y\n") == @[
      row(wlHunk, "@@ -1 +1,2 @@", 0, 0),
      row(wlContext, " x", 1, 1),
      row(wlContext, " y", 0, 0),
      row(wlContext, "", 0, 0)]
    check walkDiffLines("@@ -1 +1,2 @@\n-a\n-b\n+c\n") == @[
      row(wlHunk, "@@ -1 +1,2 @@", 0, 0),
      row(wlRemoved, "-a", 1, 0),
      row(wlRemoved, "-b", 0, 0),
      row(wlAdded, "+c", 0, 0),
      row(wlContext, "", 0, 0)]

  test "a range that is not a number, or is negative, numbers nothing":
    # `-1,x` reads as 0,0: the old side holds no line, so the first context
    # line, which needs both sides, ends the body.
    check walkDiffLines("@@ -1,x +5,2 @@\n a\n b\n") == @[
      row(wlHunk, "@@ -1,x +5,2 @@", 0, 0),
      row(wlContext, " a", 0, 0),
      row(wlContext, " b", 0, 0),
      row(wlContext, "", 0, 0)]
    check walkDiffLines("@@ --3 +1 @@\n a\n") == @[
      row(wlHunk, "@@ --3 +1 @@", 0, 0),
      row(wlContext, " a", 0, 0),
      row(wlContext, "", 0, 0)]

  test "the empty diff is one empty line with no number":
    check walkDiffLines("") == @[row(wlContext, "", 0, 0)]

  test "outside a hunk a line that is only a sign is still a change, unnumbered":
    check walkDiffLines("+\n-") == @[row(wlAdded, "+", 0, 0),
                                      row(wlRemoved, "-", 0, 0)]
    check kindOf("+++ b") == wlContext
    check kindOf("---") == wlContext
    check kindOf("@@ -1 +1 @@") == wlHunk
