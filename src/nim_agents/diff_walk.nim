## nim_agents/diff_walk.nim
##
## One walk over a unified diff's raw lines: each line's kind and its line
## numbers in the old and new file, which CodeTracer's VCS panel and
## DeepReview panel show (codetracer-pm
## spec/DeepReview/Agentic-Coding-Integration.md §4.5). Moved from
## CodeTracer's `agentic_session_vm.nim` (`diffRows`, `deepReviewLines`,
## CTF-M1 slice 8); CodeTracer's adapters map these lines to its two row
## types.
##
## Unlike `agent_harbor/change_diff.parseUnifiedDiff`, which keeps only the
## lines inside hunks, this walk keeps **every** raw line, so the panels show
## the diff text as it was handed over. The numbering is the files' own, as
## the unified format defines it
## (https://www.gnu.org/software/diffutils/manual/html_node/Detailed-Unified.html,
## https://git-scm.com/docs/diff-format):
##
## - A hunk header `@@ -a,b +c,d @@` (read by `change_diff.parseHunkHeader`)
##   sets the old count to `a` and the new count to `c`, and the following
##   `b` old-side and `d` new-side lines are the hunk's body. The header row
##   itself carries no number. A body line is held only while each side it
##   takes a number on has count left (a context line needs both sides).
## - In a hunk's body, a ` ` line (or an empty line, whose leading space an
##   editor stripped) is context and takes both numbers; a `-` line takes the
##   old number, a `+` line the new one, and each advances only its side. A
##   body line is classified by its first character alone, so a removed line
##   that reads `-- x` (shown `--- x`) is a removed line, not a file header.
##   A `\ No newline at end of file` marker takes no number and advances
##   neither side.
## - Every line outside a hunk's body -- `diff --git`, `index`, the `---` /
##   `+++` file headers, the empty string a trailing newline leaves, lines
##   past what a header counts, lines after a header that cannot be read --
##   takes no number. Its kind is read from its prefix (`kindOf`), so a bare
##   `+` / `-` line still reads as a change.
##
## "No number" is 0, as everywhere in CodeTracer's diff rows (an added line's
## old number, a removed line's new number). Before codetracer-pm issue
## `2026-11-26-agent-workspace-diffs-number-lines-from-zero-not-from-the-hunk.md`
## both counts started at 0, never read a hunk header, and counted every
## non-change line as context.

import std/strutils
import agent_harbor/change_diff

type
  WalkedLineKind* = enum
    wlHunk     ## a `@@` hunk header
    wlAdded    ## `+`: in a hunk's body, or outside one but not a `+++` header
    wlRemoved  ## `-`: in a hunk's body, or outside one but not a `---` header
    wlContext  ## everything else

  WalkedLine* = object
    kind*: WalkedLineKind
    content*: string   ## the raw line, its prefix included
    oldLine*: int      ## its number in the old file; 0 for none
    newLine*: int      ## its number in the new file; 0 for none

proc kindOf*(line: string): WalkedLineKind =
  ## The kind of one raw diff line read on its own, outside a hunk's body.
  if line.startsWith("@@"): wlHunk
  elif line.startsWith("+") and not line.startsWith("+++"): wlAdded
  elif line.startsWith("-") and not line.startsWith("---"): wlRemoved
  else: wlContext

proc walkDiffLines*(diff: string): seq[WalkedLine] =
  ## Every line of `diff` (split as `strutils.splitLines` splits it), with its
  ## kind and the numbers described above.
  var oldNo, newNo = 0          # the next old-side and new-side numbers
  var oldLeft, newLeft = 0      # what the current hunk's header still counts
  for line in diff.splitLines():
    # A body line is held only while the sides it takes a number on still
    # have count left: a context line needs both, a removed line the old
    # side, an added line the new one.
    if (oldLeft > 0 or newLeft > 0) and line.startsWith("\\"):
      result.add WalkedLine(kind: wlContext, content: line)
    elif oldLeft > 0 and newLeft > 0 and (line.len == 0 or line[0] == ' '):
      result.add WalkedLine(kind: wlContext, content: line, oldLine: oldNo,
                            newLine: newNo)
      inc oldNo; inc newNo; dec oldLeft; dec newLeft
    elif oldLeft > 0 and line.startsWith("-"):
      result.add WalkedLine(kind: wlRemoved, content: line, oldLine: oldNo)
      inc oldNo; dec oldLeft
    elif newLeft > 0 and line.startsWith("+"):
      result.add WalkedLine(kind: wlAdded, content: line, newLine: newNo)
      inc newNo; dec newLeft
    else:
      # Outside a hunk's body, or a line its body cannot hold (a truncated
      # hunk, or one past what a side counts): the body, if any, ends here.
      oldLeft = 0
      newLeft = 0
      let kind = line.kindOf()
      if kind == wlHunk:
        var hunk: DiffHunk
        # A range that does not read as numbers is parsed as 0,0, so its side
        # holds no line (and a context line, which needs both, ends the
        # body); a negative start or count opens no body at all.
        if parseHunkHeader(line, hunk) and hunk.oldStart >= 0 and
            hunk.newStart >= 0 and hunk.oldCount >= 0 and hunk.newCount >= 0:
          oldNo = hunk.oldStart
          newNo = hunk.newStart
          oldLeft = hunk.oldCount
          newLeft = hunk.newCount
      result.add WalkedLine(kind: kind, content: line)
