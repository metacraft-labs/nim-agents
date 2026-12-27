## The review record of nim-agents: a plan's spec changes, tests,
## implementation details and key source files read from its milestones
## file, the approval grammar, the tiers read from the change's diff and its
## spec files read whole, and the tabs; and a session's branch changes as
## Agent Harbor serves them. Every input is an invented plan, spec file,
## `git diff` text or served JSON written out here; no fake or mock is
## involved.

import std/[json, options, strutils, unittest]
import nim_agents/agent_harbor/[review_record, change_diff, initiatives]

const Plan = """
#+TITLE: Orbit Simulator Milestones

* Document
  :PROPERTIES:
  :current_milestone: ORB-M2
  :END:

* Milestones

** ORB-M1: Step counter
   :PROPERTIES:
   :status: completed
   :END:

*** Spec Changes
    - spec: specs/Propagator.md
      sections: Stepping; ORB-AREQ9
      summary: The propagator counts its steps and reports them.
      commits: 1a2b3c4 5d6e7f8
      approval: approved 2026-11-04 by operator (feedback fb-81c2)
    - spec: specs/Telemetry.md
      summary: Telemetry carries the step count.
      commits: 9a8b7c6
      approval: approved 2026-11-05 by operator (relayed by orbit-manager)
    - spec: specs/Glossary.md
      summary: Fixes a typo.
      commits: 0f0f0f0
      approval: "editorial"
    - spec: specs/Units.md
      summary: Distances are metres throughout.
      commits: 1111111
      approval: pending

*** Verification
    - test_name: just test step-counter
      file: tests/test_step.nim
      description: Steps are counted once per tick.
      status: passing 2026-11-04 (review) at 1a2b3c4
      vacuity_guard: asserts a non-zero count
      negative_control: a zero-length run counts nothing
      falsifying_mutation: counting twice per tick fails it
    - test_name: 'telemetry: carries the count'
      file: tests/test_telemetry.nim
      description: The count reaches the telemetry frame.
      status: failed; frame lost at high rates
    - test_name: just test units
      description: Metres throughout.
      status: pending
    - test_name: just test glossary
      description: Links resolve.
      status: done

*** Implementation Details
    The step counter lives in the propagator state:
    - =State.steps= is incremented in =step=.
    - Telemetry reads it once per frame.

    No new module was needed.

*** Key Source Files
    - =src/orbit/propagator.nim= — the stepping loop and its counter.
    - src/orbit/telemetry.nim - the frame encoder.
    - =src/orbit/measures.nim= :: unit constants.

*** Deliverables
    - [X] The counter.
    - [ ] The telemetry field.

** ORB-M2: Malformed and legacy records
   :PROPERTIES:
   :status: in_progress
   :END:

*** Spec Changes
    - spec: specs/Missing-Commits.md
      summary: No commits named.
      approval: approved 2026-11-04 by operator (feedback fb-1)
    - spec: specs/Duplicate.md
      summary: First summary.
      summary: Second summary.
      commits: 2222222
      approval: approved 2026-11-04 by operator (feedback fb-2)
    - spec: specs/Unknown-Field.md
      summary: Has a field the record does not define.
      commits: 3333333
      reviewer: someone
      approval: approved 2026-11-04 by operator (feedback fb-3)
    - spec: specs/Bad-Date.md
      summary: A date that names no day.
      commits: 4444444
      approval: approved 2026-02-30 by operator (feedback fb-4)
    - =specs/Legacy.md= — Approved by the operator in chat; the old free-text form.
    - spec: specs/Nested.md
      summary: Its approval is only in a nested list and a block.
      commits: 5555555
      - approval: approved 2026-11-04 by operator (feedback fb-5)
      #+begin_example
      approval: approved 2026-11-04 by operator (feedback fb-6)
      #+end_example
    - spec: specs/Blank-Summary.md
      summary:
      commits: 8888888
      approval: approved 2026-11-04 by operator (feedback fb-8)
    - spec: specs/Split.md
      Summary: Its fields are spread over paragraphs, around a nested list.

      commits: 9999999
      - a nested note: not a field
        approval: pending
      Approval: approved 2026-11-06 by operator (relayed by orbit-manager)

*** Spec Changes (follow-up)
    - spec: specs/Follow-Up.md
      summary: A heading with a suffix is still a Spec Changes subsection.
      commits: 6666666
      approval: pending

**** Spec Changes
     - spec: specs/Too-Deep.md
       summary: Not a direct subsection.
       commits: 7777777
       approval: approved 2026-11-04 by operator (feedback fb-7)

** ORB-M3: Nothing recorded yet
   :PROPERTIES:
   :status: planned
   :END:

*** Verification
    - test_name: just test later
      description: Pending work.
      status: pending
"""

# A change to a spec file holding requirements, two governance files, a file
# that only looks like governance, and a non-spec file with a requirement-like
# heading.
const SpecDiff = """
diff --git a/specs/Propagator.md b/specs/Propagator.md
index 1111111..2222222 100644
--- a/specs/Propagator.md
+++ b/specs/Propagator.md
@@ -10,6 +10,9 @@
 ### ORB-AREQ3 Steps are counted

-The propagator counts its steps.
+The propagator counts every step, including rejected ones.

+### ORB-AREQ7 Steps are reported
+
+Telemetry reports the step count.
-### ORB-AREQ2 The old rule
-
-Removed.
@@ -40,3 +40,3 @@ ### ORB-AREQ5 Bounded steps
 Steps are bounded.
-At most 10 per tick.
+At most 12 per tick.
 ## Notes
@@ -60,3 +60,3 @@
-### ORB-AREQ4 Old title
+### ORB-AREQ4 New title
 ## Background
-An unrelated paragraph.
+A changed unrelated paragraph.
diff --git a/AGENTS.md b/AGENTS.md
--- a/AGENTS.md
+++ b/AGENTS.md
@@ -1 +1 @@
-Old rule.
+New rule.
diff --git a/.ah/manager/behaviour.md b/.ah/manager/behaviour.md
new file mode 100644
--- /dev/null
+++ b/.ah/manager/behaviour.md
@@ -0,0 +1 @@
+Be brief.
diff --git a/docs/AGENTS-guide.md b/docs/AGENTS-guide.md
--- a/docs/AGENTS-guide.md
+++ b/docs/AGENTS-guide.md
@@ -1 +1 @@
-a
+b
diff --git a/src/README.md b/src/README.md
--- a/src/README.md
+++ b/src/README.md
@@ -1 +1,2 @@
 x
+### ORB-AREQ8 Not a spec
"""

proc numberedFile(count: int; lines: openArray[(int, string)]): string =
  ## A file of `count` lines: `filler <n>` at each number `lines` leaves out.
  var all: seq[string]
  for n in 1 .. count: all.add "filler " & $n
  for (n, text) in lines: all[n - 1] = text
  all.join("\n") & "\n"

# `specs/Propagator.md` on each side of `SpecDiff`, read whole: every line
# its hunks show at its number. ORB-AREQ3 holds lines 10-13; ORB-AREQ2 (in
# the base) and ORB-AREQ7 (in the result) run from line 14 to ORB-AREQ5's
# heading; `## Notes` ends ORB-AREQ5; ORB-AREQ4 ends at `## Background`.
const PropagatorShared = [
  (1, "# Propagator"), (2, ""), (3, "## Requirements"),
  (10, "### ORB-AREQ3 Steps are counted"), (11, ""), (13, ""), (15, ""),
  (38, "### ORB-AREQ5 Bounded steps"), (39, ""), (40, "Steps are bounded."),
  (42, "## Notes"), (61, "## Background")]
let
  PropagatorBase = numberedFile(62, @PropagatorShared & @[
    (12, "The propagator counts its steps."), (14, "### ORB-AREQ2 The old rule"),
    (16, "Removed."), (41, "At most 10 per tick."), (60, "### ORB-AREQ4 Old title"),
    (62, "An unrelated paragraph.")])
  PropagatorResult = numberedFile(62, @PropagatorShared & @[
    (12, "The propagator counts every step, including rejected ones."),
    (14, "### ORB-AREQ7 Steps are reported"), (16, "Telemetry reports the step count."),
    (41, "At most 12 per tick."), (60, "### ORB-AREQ4 New title"),
    (62, "A changed unrelated paragraph.")])
  PropagatorFiles = @[wholeFile("specs/Propagator.md", PropagatorBase, PropagatorResult)]

proc tier1(cards: openArray[TierCard]): seq[(string, RequirementChange, int)] =
  ## The tier-1 cards as (requirement, change, number of hunks); "" for a
  ## card whose requirement is unknown.
  for c in cards:
    if c.tier == stRequirement: result.add (c.requirement, c.change, c.hunks.len)

proc states(changes: openArray[SpecChange]): seq[ApprovalState] =
  for c in changes: result.add c.approval.state

proc specs(changes: openArray[SpecChange]): seq[string] =
  for c in changes: result.add c.spec

suite "the approval grammar":
  test "the four forms":
    check parseApproval("pending").state == apPending
    check parseApproval("editorial").state == apEditorial
    let byFeedback = parseApproval("approved 2026-11-04 by operator (feedback fb-81c2)")
    check byFeedback.state == apApproved
    check (byFeedback.date, byFeedback.who, byFeedback.feedbackId, byFeedback.relay) ==
      ("2026-11-04", "operator", "fb-81c2", "")
    let relayed = parseApproval("approved 2026-11-04 by operator (relayed by fm-mgr)")
    check relayed.state == apApproved
    check (relayed.who, relayed.relay) == ("operator", "fm-mgr")
    # Who and the relay may carry parentheses of their own, as Agent
    # Harbor's own gate reads them.
    check parseApproval("approved 2026-11-04 by Ada (lead) (feedback fb-9)").who == "Ada (lead)"
    let nestedRelay = parseApproval("approved 2026-11-04 by operator (relayed by Morgan (manager))")
    check nestedRelay.state == apApproved
    check (nestedRelay.who, nestedRelay.relay) == ("operator", "Morgan (manager)")
    check parseApproval("approved 2026-11-04 by A Human (feedback fb-81c2)").who == "A Human"
    check parseApproval("'approved 2026-11-04 by operator (relayed by fm-mgr)'").relay == "fm-mgr"
    check parseApproval("'pending'").state == apPending

  test "the malformed dates the record's rule names, and others":
    for value in ["approved +2026-11-04 by operator (feedback fb-1)",
                  "approved 20261-11-04 by operator (feedback fb-1)",
                  "approved 2026-02-30 by operator (feedback fb-1)",
                  "approved 2026-02-29 by operator (feedback fb-1)",
                  "approved 1900-02-29 by operator (feedback fb-1)",
                  "approved 2026-13-01 by operator (feedback fb-1)",
                  "approved 2026-11-00 by operator (feedback fb-1)",
                  "approved 2026-11-4 by operator (feedback fb-1)",
                  "approved 2026/11/04 by operator (feedback fb-1)",
                  "approved -2026-11-04 by operator (feedback fb-1)",
                  "approved 2025-02-29 by operator (feedback fb-1)",
                  "approved 2026-11-31 by operator (feedback fb-1)",
                  "approved 2026-1-04 by operator (feedback fb-1)",
                  "approved \xEF\xBC\x92\xEF\xBC\x90\xEF\xBC\x92\xEF\xBC\x96-11-04 by operator (feedback fb-1)",
                  "approved  2026-11-04 by operator (feedback fb-1)"]:
      checkpoint value
      check parseApproval(value).state == apMalformed
      check not parseApproval(value).isApproved
    # Real days, leap days included.
    check isCalendarDate("2028-02-29")
    check isCalendarDate("2000-02-29")
    check isCalendarDate("2026-12-31")
    check not isCalendarDate("2026-04-31")

  test "who, the feedback id and the relay are never empty; nothing else is a form":
    for value in ["approved 2026-11-04 by  (feedback fb-1)",
                  "approved 2026-11-04 by operator (feedback )",
                  "approved 2026-11-04 by operator (relayed by )",
                  "approved 2026-11-04 by operator",
                  "approved 2026-11-04 operator (feedback fb-1)",
                  "approved 2026-11-04 by operator (feedback fb-1) later",
                  "approved", "Approved 2026-11-04 by operator (feedback fb-1)",
                  "APPROVED 2026-11-04 by operator (feedback fb-1)",
                  "=editorial=", "[editorial]", "\"'editorial'\"", "'editorial\"",
                  "unknown", "pending review", "staged", "yes", ""]:
      checkpoint value
      check parseApproval(value).state == apMalformed

  test "one matched pair of outer quotes is stripped, and only that":
    check parseApproval("\"pending\"").state == apPending
    check parseApproval("'approved 2026-11-04 by operator (feedback fb-1)'").isApproved
    check parseApproval("\"pending'").state == apMalformed
    check parseApproval("\"\"pending\"\"").state == apMalformed
    check stripOuterQuotes("'can't'") == "can't"

  test "the words a card shows":
    check parseApproval("approved 2026-11-04 by operator (feedback fb-1)").approvalText ==
      "approved 2026-11-04 by operator (feedback fb-1)"
    check parseApproval("approved 2026-11-04 by operator (relayed by m)").approvalText ==
      "approved 2026-11-04 by operator (relayed by m)"
    check parseApproval("2026").approvalText == "malformed: approval"
    check SpecApproval(state: apUnstructured).approvalText == "approval not recorded"

suite "reading a plan's review record":
  let record = parseReviewRecord("milestones/Orbit.milestones.org", Plan)

  test "its milestones, by the same heading rule as the progress counts":
    check record.title == "Orbit Simulator Milestones"
    var ids: seq[string]
    for m in record.milestones: ids.add m.id
    check ids == @["ORB-M1", "ORB-M2", "ORB-M3"]
    check record.milestones[0].status == "completed"
    check record.milestones[1].status == "in_progress"
    check parseMilestoneHeading("** ORB-M1: Step counter") == (true, "ORB-M1", "Step counter")
    check parseMilestoneFile("p", Plan).milestones.len == record.milestones.len

  test "structured entries in every approval state":
    let m1 = record.milestones[0]
    check m1.specChanges.specs == @["specs/Propagator.md", "specs/Telemetry.md",
                                    "specs/Glossary.md", "specs/Units.md"]
    check m1.specChanges.states == @[apApproved, apApproved, apEditorial, apPending]
    let first = m1.specChanges[0]
    check first.sections == @["Stepping", "ORB-AREQ9"]
    check first.commits == @["1a2b3c4", "5d6e7f8"]
    check first.summary == "The propagator counts its steps and reports them."
    check first.approval.feedbackId == "fb-81c2"
    check first.problems.len == 0
    check first.milestoneId == "ORB-M1"
    check m1.specChanges[1].approval.relay == "orbit-manager"

  test "a missing, blank or duplicate field, or a bad approval, is malformed":
    let m2 = record.milestones[1]
    check m2.specChanges.specs[0 .. 3] == @["specs/Missing-Commits.md", "specs/Duplicate.md",
                                            "specs/Unknown-Field.md", "specs/Bad-Date.md"]
    check m2.specChanges[0].approval.state == apMalformed
    check m2.specChanges[0].approval.reason == "missing commits"
    check m2.specChanges[1].problems == @["duplicate summary"]
    check m2.specChanges[1].summary == "First summary."
    check m2.specChanges[3].problems == @["approval"]
    check m2.specChanges[3].approval.approvalText == "malformed: approval"
    let blank = m2.specChanges[6]
    check blank.spec == "specs/Blank-Summary.md"
    check blank.problems == @["missing summary"]
    check blank.approval.approvalText == "malformed: missing summary"
    for i in [0, 1, 3, 6]:
      check not m2.specChanges[i].approval.isApproved

  test "a field the record does not define is ignored, as the gate ignores it":
    # The record's rule refuses unknown approvals, not unknown fields.
    let unknown = record.milestones[1].specChanges[2]
    check unknown.problems.len == 0
    check unknown.approval.isApproved
    check unknown.approval.feedbackId == "fb-3"

  test "a record's fields across its paragraphs; keys in any case":
    let split = record.milestones[1].specChanges[7]
    check split.spec == "specs/Split.md"
    check split.summary == "Its fields are spread over paragraphs, around a nested list."
    check split.commits == @["9999999"]
    check split.problems.len == 0
    # The nested item's `approval: pending` is not the record's; the
    # paragraph after the nested list is.
    check split.approval.state == apApproved
    check split.approval.relay == "orbit-manager"

  test "an unstructured entry keeps its text and is never approved":
    let legacy = record.milestones[1].specChanges[4]
    check legacy.approval.state == apUnstructured
    check not legacy.approval.isApproved
    check legacy.spec == "specs/Legacy.md"
    check legacy.summary == "Approved by the operator in chat; the old free-text form."
    check legacy.approval.approvalText == "approval not recorded"

  test "a nested list or block never grants an approval":
    let nested = record.milestones[1].specChanges[5]
    check nested.spec == "specs/Nested.md"
    check nested.approval.state == apMalformed
    check nested.problems == @["missing approval"]

  test "a heading with a suffix is read; a deeper heading is not":
    let m2 = record.milestones[1]
    check m2.specChanges.len == 9
    check m2.specChanges[8].spec == "specs/Follow-Up.md"
    check m2.specChanges[8].approval.state == apPending
    check "specs/Too-Deep.md" notin m2.specChanges.specs

  test "verification entries by their leading token, with the annotation kept":
    let v = record.milestones[0].verifications
    check v.len == 4
    check v[0].status == vsPassing
    check v[0].annotation == "2026-11-04 (review) at 1a2b3c4"
    check v[0].vacuityGuard == "asserts a non-zero count"
    check v[0].negativeControl == "a zero-length run counts nothing"
    check v[0].falsifyingMutation == "counting twice per tick fails it"
    check v[1].testName == "telemetry: carries the count"
    check v[1].status == vsFailing
    check v[1].annotation == "frame lost at high rates"
    check v[2].status == vsPending
    check v[3].status == vsPassing
    check verificationStatusOf("flaky sometimes").status == vsUnknown
    # The server's progress counter, ported in `initiatives`, counts an
    # annotated status as none of the three; the Tests tab reads it by its
    # token. Both rules are kept, each where it belongs.
    let counts = parseMilestoneFile("p", Plan).milestones[0].verifications
    check (counts.passing, counts.failing, counts.pending) == (0, 0, 1)

  test "implementation details as written, key source files, deliverables":
    let m1 = record.milestones[0]
    check m1.implementationDetails ==
      "The step counter lives in the propagator state:\n" &
      "- =State.steps= is incremented in =step=.\n" &
      "- Telemetry reads it once per frame.\n\nNo new module was needed."
    check m1.keySourceFiles == @[
      KeySourceFile(path: "src/orbit/propagator.nim", purpose: "the stepping loop and its counter."),
      KeySourceFile(path: "src/orbit/telemetry.nim", purpose: "the frame encoder."),
      KeySourceFile(path: "src/orbit/measures.nim", purpose: "unit constants.")]
    check m1.deliverables == @[Deliverable(text: "The counter.", done: true),
                               Deliverable(text: "The telemetry field.")]
    check record.milestones[2].implementationDetails == ""

  test "a plan with no milestones, and an empty one":
    check parseReviewRecord("p", "").milestones.len == 0
    check parseReviewRecord("p", "* Milestones\n** Notes: none\n").milestones.len == 0

suite "tiers 1 and 2, from the diff":
  let diff = parseUnifiedDiff(SpecDiff)
  let cards = extractTierCards(diff, PropagatorFiles)

  test "one tier-1 card per requirement the diff adds, changes or removes":
    var tier1: seq[(string, RequirementChange)]
    for c in cards:
      if c.tier == stRequirement: tier1.add (c.requirement, c.change)
    check tier1 == @[("ORB-AREQ3", rcModified), ("ORB-AREQ7", rcAdded),
                     ("ORB-AREQ2", rcRemoved), ("ORB-AREQ5", rcModified),
                     ("ORB-AREQ4", rcModified)]
    check cards[1].heading == "ORB-AREQ7 Steps are reported"
    check cards[2].heading == "ORB-AREQ2 The old rule"
    # A retitled requirement's card has its heading in the resulting file.
    check cards[4].heading == "ORB-AREQ4 New title"
    check cards[0].path == "specs/Propagator.md"
    check cards[0].hunks.len == 1
    check cards[3].hunks[0].section == "### ORB-AREQ5 Bounded steps"
    for c in cards: check not c.requirementUnknown

  test "the current -REQ form places every line as the retired -AREQ form does":
    # The same diff and the same files with every id in its current form,
    # `<NS>-REQ<n>`: the cards are the same, with the ids as written.
    proc current(text: string): string = text.replace("-AREQ", "-REQ")
    let reqCards = extractTierCards(parseUnifiedDiff(current(SpecDiff)),
      [wholeFile("specs/Propagator.md", current(PropagatorBase),
                 current(PropagatorResult))])
    # `check`, not `require`: a failed `require` ends the whole test program,
    # and the cases after this one would not run.
    check reqCards.len == cards.len
    var tier1: seq[(string, RequirementChange)]
    for c in reqCards:
      if c.tier == stRequirement: tier1.add (c.requirement, c.change)
    check tier1 == @[("ORB-REQ3", rcModified), ("ORB-REQ7", rcAdded),
                     ("ORB-REQ2", rcRemoved), ("ORB-REQ5", rcModified),
                     ("ORB-REQ4", rcModified)]
    if reqCards.len == cards.len:
      check reqCards[1].heading == "ORB-REQ7 Steps are reported"
      check reqCards[4].heading == "ORB-REQ4 New title"
    for c in reqCards: check not c.requirementUnknown

  test "a requirement heading in either form, and the near misses":
    check requirementHeading("### ACME-REQ12: Title").id == "ACME-REQ12"
    check requirementHeading("### ACME-REQ12: Title").heading == "ACME-REQ12: Title"
    check requirementHeading("### A1-REQ3").ok
    check requirementHeading("### ACME-AREQ12: Title").id == "ACME-AREQ12"
    check not requirementHeading("#### ACME-REQ1 Deeper").ok
    check not requirementHeading("### acme-REQ1 lower").ok
    check not requirementHeading("### ACME-REQ Title").ok
    check not requirementHeading("### ACME-REQ1x Title").ok
    # near misses: one letter off, a doubled dash, no dash, or no namespace
    check not requirementHeading("### ACME-RQ1 Title").ok
    check not requirementHeading("### ACME-REQS1 Title").ok
    check not requirementHeading("### ACME-BREQ1 Title").ok
    check not requirementHeading("### ACME--REQ1 Title").ok
    check not requirementHeading("### ACMEREQ1 Title").ok
    check not requirementHeading("### -REQ1 Title").ok

  test "with no spec file read whole, one card says its requirement is unknown":
    # The hunks show ORB-AREQ3's heading and name ORB-AREQ5's after `@@`;
    # neither places a line.
    let unknown = extractTierCards(diff)
    check unknown.tier1 == @[("", rcModified, 3)]
    check unknown[0].requirementUnknown
    check (unknown[0].path, unknown[0].heading) == ("specs/Propagator.md", "")
    check unknown[1 .. ^1] == cards[5 .. ^1]   # tier 2 is the same
    check RequirementUnknownText == "requirement unknown: the file was not read whole"

  test "an entry's sections never make a tier-1 card; the diff decides":
    # The record's first entry names ORB-AREQ9 in its sections; the diff
    # does not touch it, so it stays a tier-3 card only.
    let record = parseReviewRecord("p", Plan)
    check "ORB-AREQ9" in record.milestones[0].specChanges[0].sections
    for c in cards:
      check c.requirement != "ORB-AREQ9"
    # The tab's cards: the entry stays a tier-3 card, and no tier-1 card
    # names the requirement only its sections mention.
    let tab = specCards(record.milestones[0 .. 0], diff, files = PropagatorFiles)
    var tiers: seq[(SpecTier, string)]
    for c in tab:
      tiers.add (c.tier, if c.tier == stSpec: c.entry.spec
                         elif c.tier == stRequirement: c.fromDiff.requirement
                         else: c.fromDiff.path)
    check tiers == @[(stRequirement, "ORB-AREQ3"), (stRequirement, "ORB-AREQ7"),
                     (stRequirement, "ORB-AREQ2"), (stRequirement, "ORB-AREQ5"),
                     (stRequirement, "ORB-AREQ4"), (stGovernance, "AGENTS.md"),
                     (stGovernance, ".ah/manager/behaviour.md"),
                     (stSpec, "specs/Propagator.md"), (stSpec, "specs/Telemetry.md"),
                     (stSpec, "specs/Glossary.md"), (stSpec, "specs/Units.md")]
    # With no plan, tier 3 is the diff's changed spec files.
    let noPlan = specCards([], diff, hasPlan = false, files = PropagatorFiles)
    check noPlan.len == cards.len + 1
    check noPlan[^1].entry.spec == "specs/Propagator.md"
    # Without the files, tier 1 is the one card whose requirement is unknown.
    let unread = specCards([], diff, hasPlan = false)
    check unread.len == 1 + 2 + 1
    check unread[0].fromDiff.requirementUnknown

  test "a requirement heading outside the spec roots, or text under another heading":
    for c in cards:
      check c.requirement != "ORB-AREQ8"
    check isSpecFile("specs/x.md")
    check isSpecFile("docs/Authoritative-Requirements.md")
    check not isSpecFile("src/README.md")
    check isSpecFile("design/x.md", ["design/"])
    check requirementHeading("### ACME-AREQ12: Title").id == "ACME-AREQ12"
    check requirementHeading("### A1-AREQ3").ok
    check not requirementHeading("#### ACME-AREQ1 Deeper").ok
    check not requirementHeading("### acme-AREQ1 lower").ok
    check not requirementHeading("### ACME-AREQ Title").ok
    check not requirementHeading("### ACME-AREQ1x Title").ok

  test "one tier-2 card per changed governance file":
    var tier2: seq[(string, RequirementChange)]
    for c in cards:
      if c.tier == stGovernance: tier2.add (c.path, c.change)
    check tier2 == @[("AGENTS.md", rcModified), (".ah/manager/behaviour.md", rcAdded)]
    check isGovernanceFile("sub/dir/CLAUDE.md")
    check isGovernanceFile(".ah/autonomy.md")
    check isGovernanceFile("pkg/.ah/manager/role.md")
    check not isGovernanceFile("docs/AGENTS-guide.md")
    check not isGovernanceFile(".ah/autonomy-notes.md")

  test "a task with no plan: one tier-3 card per changed spec file":
    let fromDiff = specChangesFromDiff(diff)
    check fromDiff.specs == @["specs/Propagator.md"]
    check fromDiff[0].summary == ""
    check fromDiff[0].approval.state == apUnstructured
    check specChangesFromDiff(diff, ["docs/"]).specs == @["docs/AGENTS-guide.md"]

# The reproducer: `specs/Auth.md` holds one requirement, a `#### Rationale`
# sub-heading inside it and 80 lines of body. Its `git diff` (git 2.43) edits
# a line under the sub-heading and one 78 lines below the requirement's
# heading: once with git's default function context, which names the body
# line before each hunk, and once with `*.md diff=markdown`, which names the
# nearest heading of any level -- the sub-heading. Neither names the
# requirement. The control edits the line right below the heading, which its
# hunk shows.
proc authSpec(edits: openArray[(string, string)] = []): string =
  var lines = @["# Auth", "", "### AUTH-AREQ7 Sessions expire"]
  for n in 1 .. 80:
    if n == 17: lines.add "#### Rationale"
    lines.add "para line " & $n
  for (was, now) in edits: lines[lines.find(was)] = now
  lines.join("\n") & "\n"

let
  AuthBase = authSpec()
  AuthResult = authSpec([("para line 20", "para line 20, edited under the sub-heading"),
                         ("para line 78", "para line 78, edited far below the heading")])
  AuthNear = authSpec([("para line 1", "para line 1, edited right below the heading")])
  AuthFiles = @[wholeFile("specs/Auth.md", AuthBase, AuthResult)]
  NewSpec = "# New\n\n### NEW-AREQ1 Fresh\nBody.\n"
  MixedBase = "# Mixed\n### MIX-AREQ1 First\none\n### MIX-AREQ2 Second\ntwo\n"
  MixedResult = "# Mixed\n### MIX-AREQ3 Third\nthree\n### MIX-AREQ1 First\n" &
    "one, committed\n### MIX-AREQ2 Second\ntwo, uncommitted\n"
  FenceBase = "# Fence\n### FEN-AREQ1 The real requirement\nText.\n```md\n" &
    "### FEN-AREQ2 An example inside a fence\n```\nAfter the example.\n"
  FenceResult = FenceBase.replace("After the example.", "After the example, edited.")

# `git diff` output (git 2.43): the reproducer's three; `-U0` hunks of a spec
# with fenced code, sub-headings and headings that end a section (and the
# file on each side); a new spec file and that one deleted; one file's
# committed and working-tree diffs, which `mergeBaseRelative` joins; a `-U1`
# markdown-driver hunk whose function context is a heading in fenced code.
const
  AuthPlainDiff = """
diff --git a/specs/Auth.md b/specs/Auth.md
index a0a12b3..7104ec8 100644
--- a/specs/Auth.md
+++ b/specs/Auth.md
@@ -21,7 +21,7 @@ para line 16
 para line 17
 para line 18
 para line 19
-para line 20
+para line 20, edited under the sub-heading
 para line 21
 para line 22
 para line 23
@@ -79,6 +79,6 @@ para line 74
 para line 75
 para line 76
 para line 77
-para line 78
+para line 78, edited far below the heading
 para line 79
 para line 80
"""
  AuthMarkdownDiff = """
diff --git a/specs/Auth.md b/specs/Auth.md
index a0a12b3..7104ec8 100644
--- a/specs/Auth.md
+++ b/specs/Auth.md
@@ -21,7 +21,7 @@ #### Rationale
 para line 17
 para line 18
 para line 19
-para line 20
+para line 20, edited under the sub-heading
 para line 21
 para line 22
 para line 23
@@ -79,6 +79,6 @@ #### Rationale
 para line 75
 para line 76
 para line 77
-para line 78
+para line 78, edited far below the heading
 para line 79
 para line 80
"""
  AuthNearDiff = """
diff --git a/specs/Auth.md b/specs/Auth.md
index a0a12b3..f9042f5 100644
--- a/specs/Auth.md
+++ b/specs/Auth.md
@@ -1,7 +1,7 @@
 # Auth
 
 ### AUTH-AREQ7 Sessions expire
-para line 1
+para line 1, edited right below the heading
 para line 2
 para line 3
 para line 4
"""
  SectionsDiff = """
diff --git a/specs/Sections.md b/specs/Sections.md
index 066983f..b2f9023 100644
--- a/specs/Sections.md
+++ b/specs/Sections.md
@@ -8 +8 @@ Intro.
-### SEC-AREQ9 nor is this, inside the fence
+### SEC-AREQ9 nor is this, inside the fence (edited)
@@ -12 +12 @@ Intro.
-## nor this, inside a tilde fence
+## nor this, inside a tilde fence (edited)
@@ -14 +14 @@ Intro.
-After the fences.
+After the fences, edited.
@@ -19 +19 @@ Before the detail.
-Deep in the detail.
+Deep in the detail, edited.
@@ -21 +21 @@ Deep in the detail.
-Under a heading of the same level.
+Under a heading of the same level, edited.
@@ -23 +23 @@ Under a heading of the same level.
-Second body.
+Second body, edited.
@@ -25 +25 @@ Second body.
-Under a higher heading.
+Under a higher heading, edited.
"""
  SectionsBase = """
# Sections

### SEC-AREQ1 Fenced code stays inside
Intro.

```sh
# a shell comment is not a heading
### SEC-AREQ9 nor is this, inside the fence
```

~~~
## nor this, inside a tilde fence
~~~
After the fences.
#tag is not a heading
    # indented four spaces: code
Before the detail.
#### Detail
Deep in the detail.
### Notes
Under a heading of the same level.
### SEC-AREQ2 Second
Second body.
## Background
Under a higher heading.
"""
  SectionsResult = """
# Sections

### SEC-AREQ1 Fenced code stays inside
Intro.

```sh
# a shell comment is not a heading
### SEC-AREQ9 nor is this, inside the fence (edited)
```

~~~
## nor this, inside a tilde fence (edited)
~~~
After the fences, edited.
#tag is not a heading
    # indented four spaces: code
Before the detail.
#### Detail
Deep in the detail, edited.
### Notes
Under a heading of the same level, edited.
### SEC-AREQ2 Second
Second body, edited.
## Background
Under a higher heading, edited.
"""
  AddedDeletedDiff = """
diff --git a/specs/New.md b/specs/New.md
new file mode 100644
index 0000000..d711baf
--- /dev/null
+++ b/specs/New.md
@@ -0,0 +1,4 @@
+# New
+
+### NEW-AREQ1 Fresh
+Body.
diff --git a/specs/Sections.md b/specs/Sections.md
deleted file mode 100644
index 066983f..0000000
--- a/specs/Sections.md
+++ /dev/null
@@ -1,25 +0,0 @@
-# Sections
-
-### SEC-AREQ1 Fenced code stays inside
-Intro.
-
-```sh
-# a shell comment is not a heading
-### SEC-AREQ9 nor is this, inside the fence
-```
-
-~~~
-## nor this, inside a tilde fence
-~~~
-After the fences.
-#tag is not a heading
-    # indented four spaces: code
-Before the detail.
-#### Detail
-Deep in the detail.
-### Notes
-Under a heading of the same level.
-### SEC-AREQ2 Second
-Second body.
-## Background
-Under a higher heading.
"""
  MixedCommittedDiff = """
diff --git a/specs/Mixed.md b/specs/Mixed.md
index f10e249..0cb207e 100644
--- a/specs/Mixed.md
+++ b/specs/Mixed.md
@@ -3 +3 @@
-one
+one, committed
"""
  MixedUncommittedDiff = """
diff --git a/specs/Mixed.md b/specs/Mixed.md
index 0cb207e..41580df 100644
--- a/specs/Mixed.md
+++ b/specs/Mixed.md
@@ -1,0 +2,2 @@
+### MIX-AREQ3 Third
+three
@@ -5 +7 @@ one, committed
-two
+two, uncommitted
"""
  FenceDiff = """
diff --git a/specs/Fence.md b/specs/Fence.md
index d4e51a3..d51a3b9 100644
--- a/specs/Fence.md
+++ b/specs/Fence.md
@@ -6,2 +6,2 @@ ### FEN-AREQ2 An example inside a fence
 ```
-After the example.
+After the example, edited.
"""

suite "a changed line's requirement, from the spec file read whole":
  test "an edit far below its requirement's heading, and one under its sub-heading":
    let diff = parseUnifiedDiff(AuthPlainDiff)
    check diff.files[0].hunks.len == 2
    check diff.files[0].hunks[0].section == "para line 16"
    check diff.files[0].hunks[1].section == "para line 74"
    let cards = extractTierCards(diff, AuthFiles)
    check cards.tier1 == @[("AUTH-AREQ7", rcModified, 2)]
    check cards[0].heading == "AUTH-AREQ7 Sessions expire"
    check cards[0].path == "specs/Auth.md"
    check not cards[0].requirementUnknown

  test "the same edits under diff=markdown, whose function context is the sub-heading":
    let diff = parseUnifiedDiff(AuthMarkdownDiff)
    check diff.files[0].hunks[0].section == "#### Rationale"
    check diff.files[0].hunks[1].section == "#### Rationale"
    let cards = extractTierCards(diff, AuthFiles)
    check cards.tier1 == @[("AUTH-AREQ7", rcModified, 2)]
    check cards[0].heading == "AUTH-AREQ7 Sessions expire"

  test "control: the line right below the heading":
    let cards = extractTierCards(parseUnifiedDiff(AuthNearDiff),
                                 [wholeFile("specs/Auth.md", AuthBase, AuthNear)])
    check cards.tier1 == @[("AUTH-AREQ7", rcModified, 1)]

  test "a file not read whole: one card that says its requirement is unknown":
    # Never one the hunk's headings place: not even the control's, whose
    # hunk shows the requirement's heading.
    for text in [AuthPlainDiff, AuthMarkdownDiff, AuthNearDiff]:
      let diff = parseUnifiedDiff(text)
      let cards = extractTierCards(diff)
      check cards.tier1 == @[("", rcModified, diff.files[0].hunks.len)]
      check cards[0].requirementUnknown
      check (cards[0].path, cards[0].heading) == ("specs/Auth.md", "")
    # Each side on its own: the base places the removed line, and the added
    # line, whose resulting file is not read, goes to the unknown card.
    let baseOnly = extractTierCards(parseUnifiedDiff(AuthNearDiff),
      [WholeFile(path: "specs/Auth.md", base: some(AuthBase))])
    check baseOnly.tier1 == @[("AUTH-AREQ7", rcModified, 1), ("", rcModified, 1)]
    check baseOnly[1].requirementUnknown
    # A file the diff does not change is not read for it.
    check extractTierCards(parseUnifiedDiff(AuthNearDiff),
                           [wholeFile("specs/Other.md", AuthBase, AuthNear)]).tier1 ==
      @[("", rcModified, 1)]

  test "a file that does not hold the lines its hunks number was not read whole":
    # The resulting file one line off: its added lines' requirement is
    # unknown, and the base still places the removed lines.
    let shifted = "# Preface\n" & AuthResult
    let cards = extractTierCards(parseUnifiedDiff(AuthPlainDiff),
                                 [wholeFile("specs/Auth.md", AuthBase, shifted)])
    check cards.tier1 == @[("AUTH-AREQ7", rcModified, 2), ("", rcModified, 2)]
    # The base given for the result: its added lines' text differs.
    check extractTierCards(parseUnifiedDiff(AuthPlainDiff),
                           [wholeFile("specs/Auth.md", AuthBase, AuthBase)]).tier1 ==
      @[("AUTH-AREQ7", rcModified, 2), ("", rcModified, 2)]

  test "a section ends at the next heading of the same or a higher level":
    # Its sub-heading stays inside it; a `#` line in fenced code (backticks
    # or tildes), `#tag` and a line indented four spaces are no headings, so
    # SEC-AREQ9, inside a fence, is no requirement. Lines under `### Notes`
    # and `## Background` belong to none and make no card.
    let cards = extractTierCards(parseUnifiedDiff(SectionsDiff),
                                 [wholeFile("specs/Sections.md", SectionsBase, SectionsResult)])
    check cards.tier1 == @[("SEC-AREQ1", rcModified, 4), ("SEC-AREQ2", rcModified, 1)]
    var fenced: seq[int]
    for h in cards[0].hunks: fenced.add h.newStart
    check fenced == @[8, 12, 14, 19]
    check cards[1].heading == "SEC-AREQ2 Second"

  test "a heading the hunk names never places a line, one in fenced code included":
    # git's markdown driver names the nearest line that looks like a
    # heading, in fenced code too; the file read whole says the line is
    # FEN-AREQ1's.
    let diff = parseUnifiedDiff(FenceDiff)
    check diff.files[0].hunks[0].section == "### FEN-AREQ2 An example inside a fence"
    check extractTierCards(diff, [wholeFile("specs/Fence.md", FenceBase, FenceResult)]).tier1 ==
      @[("FEN-AREQ1", rcModified, 1)]

  test "an added and a deleted spec file":
    let diff = parseUnifiedDiff(AddedDeletedDiff)
    let cards = extractTierCards(diff, [wholeFile("specs/New.md", "", NewSpec),
                                        wholeFile("specs/Sections.md", SectionsBase, "")])
    check cards.tier1 == @[("NEW-AREQ1", rcAdded, 1), ("SEC-AREQ1", rcRemoved, 1),
                           ("SEC-AREQ2", rcRemoved, 1)]
    check cards[0].heading == "NEW-AREQ1 Fresh"
    check cards[1].heading == "SEC-AREQ1 Fenced code stays inside"
    # Not read whole: each file's card has the file's own change.
    let unread = extractTierCards(diff)
    check unread.tier1 == @[("", rcAdded, 1), ("", rcRemoved, 1)]
    check (unread[0].path, unread[1].path) == ("specs/New.md", "specs/Sections.md")

  test "a file joined from both diffs: lines numbered between them are unknown":
    # The committed hunk's added line and the working tree's removed line are
    # numbered in the committed file, which is neither the base nor the
    # result; the other two are placed.
    let joined = mergeBaseRelative(parseUnifiedDiff(MixedCommittedDiff),
                                   parseUnifiedDiff(MixedUncommittedDiff))
    check joined.files[0].origin == coBoth
    let cards = extractTierCards(joined, [wholeFile("specs/Mixed.md", MixedBase, MixedResult)])
    check cards.tier1 == @[("MIX-AREQ1", rcModified, 1), ("", rcModified, 2),
                           ("MIX-AREQ3", rcAdded, 1), ("MIX-AREQ2", rcModified, 1)]
    check cards[1].requirementUnknown
    # Each diff alone is one diff of its own two files.
    check extractTierCards(parseUnifiedDiff(MixedUncommittedDiff),
                           [wholeFile("specs/Mixed.md", MixedBase.replace("one", "one, committed"),
                                      MixedResult)]).tier1 ==
      @[("MIX-AREQ3", rcAdded, 1), ("MIX-AREQ2", rcModified, 1)]

  test "the Spec Changes tab reads the files its caller passes":
    let diff = parseUnifiedDiff(AuthPlainDiff)
    let read = specCards([], diff, hasPlan = false, files = AuthFiles)
    check (read[0].tier, read[0].fromDiff.requirement) == (stRequirement, "AUTH-AREQ7")
    let unread = specCards([], diff, hasPlan = false)
    check (unread[0].tier, unread[0].fromDiff.requirementUnknown) == (stRequirement, true)
    check read[^1].entry.spec == "specs/Auth.md"

suite "tabs, scope and tests":
  let record = parseReviewRecord("p", Plan)

  test "the four tabs in the reviewer's order; two for a task with no plan":
    check tabsOf(hasPlan = true) == @[rtSpecChanges, rtTests, rtImplementation, rtCode]
    check tabsOf(hasPlan = false) == @[rtSpecChanges, rtCode]
    check $rtImplementation == "Implementation Details"
    check tabLabel(rtSpecChanges, compact = true) == "Specs"
    check tabLabel(rtImplementation, compact = true) == "Details"
    check tabLabel(rtImplementation) == "Implementation Details"

  test "counts, and the tab a panel opens on":
    let diff = parseUnifiedDiff(SpecDiff)
    let cards = extractTierCards(diff, PropagatorFiles)
    let all = record.scopeOf()
    let tabs = tabsOf(true)
    var counts: seq[int]
    for t in tabs: counts.add tabCount(t, all, cards, diff)
    check counts == @[7 + 13, 5, 4, 5]
    check firstTabWithContent(tabs, counts) == rtSpecChanges
    # With no spec change in scope, the panel opens on Tests.
    let m3 = record.scopeOf("ORB-M3")
    counts.setLen 0
    for t in tabs: counts.add tabCount(t, m3, [], ChangeDiff())
    check counts == @[0, 1, 0, 0]
    check firstTabWithContent(tabs, counts) == rtTests
    # Nothing anywhere: the first tab.
    check firstTabWithContent(tabs, [0, 0, 0, 0]) == rtSpecChanges
    check firstTabWithContent(tabsOf(false), [0, 3]) == rtCode

  test "scope: all milestones, one, or a task's":
    check record.scopeOf().len == 3
    check record.scopeOf("ORB-M2")[0].id == "ORB-M2"
    check record.scopeOf("ORB-M9").len == 0
    check record.restrictTo(["ORB-M3", "ORB-M1"]).milestones.len == 2
    check record.restrictTo(["ORB-M3", "ORB-M1"]).milestones[0].id == "ORB-M1"
    check keySourcePaths(record.milestones).len == 3

  test "tests grouped by milestone, failing first":
    let groups = testGroups(record.milestones)
    check groups.len == 2
    check groups[0].milestoneId == "ORB-M1"
    check groups[0].entries[0].status == vsFailing
    check groups[0].entries[0].testName == "telemetry: carries the count"
    check groups[0].entries[1].testName == "just test step-counter"
    check groups[1].milestoneId == "ORB-M3"
    # A group with a failing entry goes before one without, whatever the plan order.
    let reversed = testGroups([record.milestones[2], record.milestones[0]])
    check reversed[0].milestoneId == "ORB-M1"

suite "the proposed served record":
  test "read leniently; an approval is parsed from its text":
    let node = parseJson("""{"path": "p", "title": "T", "milestones": [
      {"id": "ORB-M1", "title": "Step counter", "status": "completed",
       "implementationDetails": "Notes.",
       "specChanges": [
         {"spec": "specs/A.md", "summary": "s", "commits": ["abc"],
          "approval": "approved 2026-11-04 by operator (feedback fb-1)"},
         {"spec": "specs/B.md", "summary": "s", "commits": ["abc"],
          "approval": "approved 2026-02-30 by operator (feedback fb-1)"},
         {"spec": "specs/C.md", "summary": "s", "commits": ["abc"], "approval": "staged"},
         {"spec": "specs/D.md", "commits": ["abc"], "approval": "pending"},
         {"spec": "specs/E.md", "raw": "legacy"}],
       "verifications": [{"testName": "t", "status": "passing 2026-11-04"}],
       "keySourceFiles": ["src/a.nim", {"path": "src/b.nim", "purpose": "b"}],
       "unknownField": 1}]}""")
    let r = reviewRecordFromJson(node)
    let m = r.milestones[0]
    # `staged` is no approval: a staged change is a tier-1 or tier-2 card.
    check m.specChanges.states == @[apApproved, apMalformed, apMalformed, apMalformed,
                                    apUnstructured]
    check m.specChanges[3].problems == @["missing summary"]
    check m.verifications[0].status == vsPassing
    check m.keySourceFiles[1] == KeySourceFile(path: "src/b.nim", purpose: "b")
    check m.implementationDetails == "Notes."
    check reviewRecordFromJson(newJNull()).milestones.len == 0

  test "staged cards are served only, and sit in their tier, before the record's entries":
    let r = reviewRecordFromJson(parseJson("""{"milestones": [], "stagedCards": [
      {"tier": "governance", "path": "AGENTS.md", "origin": "operator-distilled"},
      {"tier": "requirements", "path": "specs/Propagator.md", "requirement": "ORB-AREQ11",
       "heading": "ORB-AREQ11 Steps are logged", "change": "added",
       "origin": "operator-distilled"}]}"""))
    check r.stagedCards.len == 2
    for c in r.stagedCards: check c.staged
    check r.stagedCards[0].tier == stGovernance
    check r.stagedCards[1].tier == stRequirement
    check r.stagedCards[1].change == rcAdded
    check r.stagedCards[1].origin == "operator-distilled"
    # Nothing read from a plan or a diff is staged.
    for c in extractTierCards(parseUnifiedDiff(SpecDiff), PropagatorFiles): check not c.staged
    for c in extractTierCards(parseUnifiedDiff(SpecDiff)): check not c.staged
    let plan = parseReviewRecord("p", Plan)
    check plan.stagedCards.len == 0
    let tab = specCards(plan.milestones[0 .. 0], parseUnifiedDiff(SpecDiff),
                        staged = r.stagedCards, files = PropagatorFiles)
    var shape: seq[(SpecTier, bool, string)]
    for c in tab:
      shape.add (c.tier, c.fromDiff.staged,
                 if c.tier == stSpec: c.entry.spec
                 elif c.tier == stRequirement: c.fromDiff.requirement
                 else: c.fromDiff.path)
    check shape == @[
      (stRequirement, false, "ORB-AREQ3"), (stRequirement, false, "ORB-AREQ7"),
      (stRequirement, false, "ORB-AREQ2"), (stRequirement, false, "ORB-AREQ5"),
      (stRequirement, false, "ORB-AREQ4"), (stRequirement, true, "ORB-AREQ11"),
      (stGovernance, false, "AGENTS.md"), (stGovernance, false, ".ah/manager/behaviour.md"),
      (stGovernance, true, "AGENTS.md"),
      (stSpec, false, "specs/Propagator.md"), (stSpec, false, "specs/Telemetry.md"),
      (stSpec, false, "specs/Glossary.md"), (stSpec, false, "specs/Units.md")]

suite "a session's branch changes, as served":
  const served = """{"repo":"/work/orbit","branch":"session/orbit-steps",
    "sessionId":"5e551011-0000-4000-8000-00000000c0de","sessionAlias":"orbit steps",
    "stage":"waiting_for_review",
    "record":{"areq_changes":[{"id":"ORB-REQ9","path":"specs/Propagator.md","change":"added"}],
      "wide_blast_radius":[],
      "spec_files":[{"path":"specs/Propagator.md","status":"modified","category":"spec",
        "wide_blast_radius":false}],
      "test_files":[{"path":"tests/test_steps.nim","status":"added","category":"test",
        "wide_blast_radius":false}],
      "implementation_files":[{"path":"src/steps.nim","status":"added",
        "category":"implementation","wide_blast_radius":true},
        {"path":"specs/Propagator.md","status":"modified","category":"implementation"}],
      "other_files":[{"path":"README.md","status":"modified","category":"other"}]},
    "byMilestone":[{"key":"ORB-M2","label":"Step counter","kind":"milestone",
      "record":{"spec_files":[],"test_files":[],"implementation_files":[
        {"path":"src/steps.nim","status":"added","category":"implementation"}],
        "other_files":[]}},
      {"key":"unattributed","label":"Unattributed","kind":"milestone","record":{"other_files":[
        {"path":"README.md","status":"modified","category":"other"}]}}],
    "byCommit":[{"key":"1a2b3c4","label":"count steps","kind":"commit","record":{}},
      {"key":"5d6e7f8","label":"document steps","kind":"commit","record":{"other_files":[
        {"path":"README.md","status":"modified","category":"other"}]}}]}"""

  test "every field is read, the record's members in snake_case":
    let c = branchChangesFromJson(parseJson(served))
    check c.repo == "/work/orbit"
    check c.branch == "session/orbit-steps"
    check c.sessionId == "5e551011-0000-4000-8000-00000000c0de"
    check c.sessionAlias == "orbit steps"
    check c.stage == bsWaitingForReview
    check c.stageText == "waiting_for_review"
    check c.record.specFiles.len == 1
    check c.record.specFiles[0] == BranchFileChange(path: "specs/Propagator.md",
      status: "modified", category: "spec", wideBlastRadius: false)
    check c.record.testFiles[0].path == "tests/test_steps.nim"
    check c.record.implementationFiles[0].wideBlastRadius
    check not c.record.implementationFiles[1].wideBlastRadius
    check c.record.otherFiles[0].status == "modified"
    check c.byMilestone.len == 2
    check c.byMilestone[0].key == "ORB-M2"
    check c.byMilestone[1].key == "unattributed"
    check c.byMilestone[0].kind == "milestone"
    check c.byMilestone[0].record.implementationFiles[0].path == "src/steps.nim"
    check c.byCommit.len == 2
    check c.byCommit[0].label == "count steps"
    check c.byCommit[0].record.isEmpty
    check c.byCommit[1].key == "5d6e7f8"
    check not c.byCommit[1].record.isEmpty

  test "a record is empty only with no file in any of its four lists":
    let one = BranchFileChange(path: "x", status: "deleted", category: "other")
    check BranchRecord().isEmpty
    check not BranchRecord(specFiles: @[one]).isEmpty
    check not BranchRecord(testFiles: @[one]).isEmpty
    check not BranchRecord(implementationFiles: @[one]).isEmpty
    check not BranchRecord(otherFiles: @[one]).isEmpty
    check BranchRecord(otherFiles: @[one]).committedPaths == @["x"]

  test "the committed paths: each once, spec, test, implementation, other":
    let c = branchChangesFromJson(parseJson(served))
    check c.record.committedPaths == @["specs/Propagator.md", "tests/test_steps.nim",
      "src/steps.nim", "README.md"]
    check BranchRecord().committedPaths.len == 0

  test "each stage, as a reader says it":
    for (text, stage, label) in [("working", bsWorking, "working"),
        ("waiting_for_review", bsWaitingForReview, "waiting for review"),
        ("landing", bsLanding, "landing"),
        ("landed_elsewhere", bsOther, "landed elsewhere"), ("", bsOther, "")]:
      let c = branchChangesFromJson(%*{"stage": text})
      check c.stage == stage
      check c.stageLabel == label

  test "a session with no branch, and a branch with nothing committed":
    let none = branchChangesFromJson(parseJson("""{"repo":"","branch":"",
      "sessionId":"s","sessionAlias":null,"stage":"working",
      "record":{"areq_changes":[],"wide_blast_radius":[],"spec_files":[],
      "test_files":[],"implementation_files":[],"other_files":[]},
      "byMilestone":[],"byCommit":[]}"""))
    check none.branch == ""
    check none.sessionAlias == ""
    check none.record.isEmpty
    check none.byCommit.len == 0

  test "leniently: missing, mistyped and unknown fields read as empty":
    let absent: JsonNode = nil
    check branchChangesFromJson(absent).record.isEmpty
    for node in [newJNull(), %*[], %*"text", %*{}, %*{"record": "x", "byCommit": {},
        "repo": 3, "stage": 1, "extra": true}]:
      let c = branchChangesFromJson(node)
      check c.repo == ""
      check c.branch == ""
      check c.stage == bsOther
      check c.record.isEmpty
      check c.byCommit.len == 0
      check c.byMilestone.len == 0
    let c = branchChangesFromJson(parseJson("""{"record":{"spec_files":[
      {"status":"added"}, "specs/a.md", {"path":"specs/b.md","wide_blast_radius":"yes"}],
      "specFiles":[{"path":"camel/ignored.md"}]},
      "byCommit":[3, {"key":"k"}]}"""))
    check c.record.specFiles.len == 1
    check c.record.specFiles[0].path == "specs/b.md"
    check not c.record.specFiles[0].wideBlastRadius
    check c.record.committedPaths == @["specs/b.md"]
    check c.byCommit.len == 1
    check c.byCommit[0].key == "k"
    check c.byCommit[0].record.isEmpty
