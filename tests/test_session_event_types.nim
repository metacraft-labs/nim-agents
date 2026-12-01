## Every Agent Harbor session event type is named, and each one reaches the
## activity timeline as a line: its own words, or a deliberate generic row.
##
## 1. THE GUARD. `session_event_types.SessionEventTypes` is held to the
##    `SessionEvent` union in Agent Harbor's published OpenAPI document
##    (`public-repo/api/openapi.json`): every `oneOf` variant's `type` is in
##    the table, and every table entry is a variant. A type the server adds,
##    or drops, fails here by name. It is checked twice:
##
##    - ALWAYS, against the dated copy of the union's types in
##      `tests/fixtures/agent-harbor-session-event-types.json`, which names
##      the agent-harbor revision and date it was taken from. This is what a
##      CI run checks: CI has no agent-harbor checkout.
##    - WHENEVER the live document is present: `$AGENT_HARBOR_OPENAPI_JSON`
##      when that is set (a file it names must exist), else
##      `ah/agent-harbor/public-repo/api/openapi.json` in the workspace that
##      holds this checkout. When there is none, the test says that it
##      checked only the copy, and does not fail. Against the live document
##      it fails only on a type the document has and the table does not
##      name: the server added one. A type the table names that the
##      document lacks is a note naming the document's revision, not a
##      failure: other workspaces keep older agent-harbor checkouts. When the
##      server adds a type, refresh the copy (its revision and date too) and
##      decide how the new type is shown.
##
## 2. EVERY TYPE REACHES THE TIMELINE. One event of each of the 61 types,
##    in its wire shape, is decoded by nim-agent-harbor's `eventFromJson`,
##    projected by `harborEventToAgentEvent` and folded
##    (`activity_groups.applyJson`), as a live session's stream is. Each
##    becomes one item with a non-empty line. A `sepGenericRow` type's line
##    is its type with `_` as spaces; a `sepOwnLine` type's line is not.
##
## 3. THE FIRST PRESENTATIONS. The blocking waits, spend and budget, the
##    plan, `turn_complete` and `user_input` read as the lines below,
##    written out by hand. A line never carries a question's prompt, an
##    approval's summary, an instruction's content or a budget override's
##    note: a fleet row shows these lines to callers that may not own the
##    session (`activity_words`).
##
## No test doubles: the inputs are invented events in the wire shapes of
## Agent Harbor's schema, and everything they pass through is production.
import std/[json, os, osproc, sets, strutils, unittest]
import nim_agents/activity_groups
import nim_agents/agent_harbor/session_event_types

const Session = "5ca1ab1e-0d01-4d00-8000-00000000e001"
const Minus = "\xE2\x88\x92"

# ---------------------------------------------------------------------------
# The server's list
# ---------------------------------------------------------------------------

proc workspaceDocument(): string =
  ## `ah/agent-harbor/public-repo/api/openapi.json` in the nearest directory
  ## above this checkout that holds one, or "".
  var dir = currentSourcePath().parentDir
  while true:
    let candidate = dir / "ah" / "agent-harbor" / "public-repo" / "api" /
                    "openapi.json"
    if fileExists(candidate): return candidate
    let parent = dir.parentDir
    if parent == dir or parent.len == 0: return ""
    dir = parent

proc serverTypes(path: string): seq[string] =
  ## The `type` of every variant of the document's `SessionEvent` union.
  let union = parseFile(path){"components", "schemas", "SessionEvent", "oneOf"}
  doAssert not union.isNil, path & " has no SessionEvent oneOf"
  for variant in union:
    var name = ""
    for part in variant{"allOf"}:
      let tag = part{"properties", "type", "enum"}
      if not tag.isNil and tag.len == 1: name = tag[0].getStr
    doAssert name.len > 0, "a SessionEvent variant without a type tag: " & $variant
    result.add name

const VendoredList = currentSourcePath().parentDir / "fixtures" /
                     "agent-harbor-session-event-types.json"

proc vendoredTypes(): (seq[string], string) =
  ## The dated copy's types, and where they came from.
  let copy = parseFile(VendoredList)
  for name in copy{"types"}: result[0].add name.getStr
  result[1] = "agent-harbor " & copy{"agentHarborRevision"}.getStr &
    " (" & copy{"agentHarborBranch"}.getStr & ", " &
    copy{"revisionDate"}.getStr & ")"

type ListDifference = object
  unnamed: seq[string]  ## types the list has that the table does not name
  missing: seq[string]  ## types the table names that the list lacks
  repeated: bool        ## a type listed twice

proc differenceFrom(listed: seq[string]): ListDifference =
  ## How the table and `listed` differ, each difference by name.
  var named = initHashSet[string]()
  for entry in SessionEventTypes: named.incl entry.wire
  for wire in listed:
    if wire notin named: result.unnamed.add wire
  let served = listed.toHashSet
  for entry in SessionEventTypes:
    if entry.wire notin served: result.missing.add entry.wire
  result.repeated = listed.len != served.len

template checkAgainst(listed: seq[string]; source: string;
                      olderListMayLack = false) =
  ## The table and `listed` are the same set; each difference is named.
  ## With `olderListMayLack`, a type the table names that `listed` lacks is
  ## printed as a note instead of failing: `listed` may come from an older
  ## server than the table was written for. A template, so that its checks
  ## fail the test they are written in.
  let difference = differenceFrom(listed)
  checkpoint "list: " & source
  checkpoint "types the list has that the table does not name: " &
    difference.unnamed.join(", ")
  checkpoint "types the table names that the list does not have: " &
    difference.missing.join(", ")
  check difference.unnamed.len == 0
  if olderListMayLack:
    if difference.missing.len > 0:
      echo "    NOTE: ", source, " lacks ", difference.missing.len,
        " type(s) the table names (an older server?): ",
        difference.missing.join(", ")
  else:
    check difference.missing.len == 0
  check not difference.repeated

proc documentRevision(path: string): string =
  ## The agent-harbor commit the document at `path` is checked out at, or
  ## "an unknown revision" when it is not in a git checkout.
  let (output, code) = execCmdEx("git -C " & quoteShell(path.parentDir) &
                                 " rev-parse --short=10 HEAD")
  if code == 0 and output.strip.len > 0: "agent-harbor " & output.strip
  else: "an unknown revision"

suite "the table names every type Agent Harbor's SessionEvent union has":
  test "the table and the dated copy of the server's list are the same set":
    let (types, source) = vendoredTypes()
    check types.len > 0
    checkAgainst(types, "the dated copy, from " & source)

  test "the live document names no type the table lacks, when it is present":
    let fromEnv = getEnv("AGENT_HARBOR_OPENAPI_JSON")
    let path = if fromEnv.len > 0: fromEnv else: workspaceDocument()
    if fromEnv.len > 0 and not fileExists(fromEnv):
      # Named but missing is a mistake in the run, not an absent checkout.
      checkpoint "AGENT_HARBOR_OPENAPI_JSON names no file: " & fromEnv
      fail()
    elif path.len == 0:
      echo "    NOT MEASURED against the live document: no agent-harbor ",
        "checkout at ah/agent-harbor and AGENT_HARBOR_OPENAPI_JSON unset; ",
        "checked only the dated copy, from ", vendoredTypes()[1]
    else:
      checkAgainst(serverTypes(path), "the live document " & path & " at " &
                   documentRevision(path), olderListMayLack = true)

  test "the table names each type once":
    var seen = initHashSet[string]()
    for entry in SessionEventTypes:
      check entry.wire notin seen
      seen.incl entry.wire
    check SessionEventTypes.len == 61

  test "a blocking wait names how it is answered":
    for entry in SessionEventTypes:
      if entry.group == segBlockingWait:
        check entry.answer != seaNone

# ---------------------------------------------------------------------------
# Folding one event
# ---------------------------------------------------------------------------

proc sampleOf(wire: string): JsonNode =
  ## One event of type `wire` with the fields a real one always carries
  ## where its line is built from them: `log` and `thought` carry their text
  ## (an empty one is no line), and `orchestration` its required `kind`.
  ## Every other type is its bare `type`, which each must survive.
  case wire
  of "log": %*{"type": wire, "level": "info", "message": "compiling"}
  of "thought": %*{"type": wire, "thought": "the test fails first"}
  of "orchestration": %*{"type": wire, "kind": "review_requested"}
  else: %*{"type": wire}

proc at(body: JsonNode): JsonNode =
  result = body.copy
  result["timestamp"] = %3_000_000

proc folded(event: JsonNode): seq[TimelineItem] =
  ## The items one event folds into, on its own, in a fresh timeline.
  var fold = initTimelineFold()
  discard fold.applyJson(Session, at(event))
  fold.items

proc lineOf(event: JsonNode): string =
  let items = folded(event)
  if items.len == 1: items[0].line else: "<" & $items.len & " items>"

proc kindOf(event: JsonNode): TimelineItemKind =
  let items = folded(event)
  doAssert items.len == 1, $items.len & " items for " & $event
  items[0].kind

suite "every type reaches the timeline as a line":
  test "one item, with a line, for each of the 61 types":
    for entry in SessionEventTypes:
      checkpoint entry.wire
      let items = folded(sampleOf(entry.wire))
      case entry.presentation
      of sepRefinesWait:
        check items.len == 0
      of sepGenericRow, sepOwnLine:
        check items.len == 1
        if items.len == 1:
          check items[0].line.strip.len > 0
          let generic = entry.wire.replace('_', ' ')
          if entry.presentation == sepGenericRow:
            check items[0].line == generic
          else:
            check items[0].line != generic

# ---------------------------------------------------------------------------
# The first presentations, by hand
# ---------------------------------------------------------------------------

suite "blocking waits":
  test "an approval names its category, never its summary":
    let event = %*{"type": "approval_required", "request": "appr-7",
                   "category": "publication.approve",
                   "summary": "Publish release 2.0 to the public registry"}
    check lineOf(event) == "Approval required (publication.approve)"
    check kindOf(event) == tikQuestion

  test "a sign-in names its service":
    let event = %*{"type": "login_required", "request": "login-3",
                   "provider": "chatgpt", "surface": ""}
    check lineOf(event) == "Sign-in required (chatgpt)"
    check kindOf(event) == tikQuestion

  test "a question names its kind, never its prompt":
    let event = %*{"type": "agent_question", "request": "q-1",
                   "kind": "single_choice", "prompt": "Which branch?",
                   "options": "[]"}
    check lineOf(event) == "Asked a single-choice question"
    check kindOf(event) == tikQuestion

  test "a wait's kind refines the wait it follows, in place":
    for (kind, expected) in [("question_pending", tikQuestion),
                             ("turn_ended", tikStatus)]:
      var fold = initTimelineFold()
      discard fold.applyJson(Session, at(%*{"type": "session_awaiting_input",
                                            "request": "hook-1"}))
      discard fold.applyJson(Session, at(%*{
        "type": "session_awaiting_input_kind", "request": "hook-1",
        "kind": kind}))
      check fold.items.len == 1
      check fold.items[0].kind == expected

suite "spend and budget":
  test "a spend warning names the spend, the limit and its window":
    check lineOf(%*{"type": "spend_warning", "scope": "branch",
                    "window": "daily", "unit": "usd", "limit": 10_000_000,
                    "spent": 8_200_000, "soft_warn_percent": 80}) ==
      "Spend warning: $8.20 of the $10.00 daily limit (branch)"
    check lineOf(%*{"type": "spend_warning", "scope": "campaign",
                    "window": "weekly", "unit": "tokens", "limit": 500000,
                    "spent": 410000, "soft_warn_percent": 80}) ==
      "Spend warning: 410000 tokens of the 500000 tokens weekly limit (campaign)"

  test "a tripped budget blocks the session until it is raised":
    let event = %*{"type": "budget_circuit_breaker_tripped",
                   "scope": "campaign", "window": "per_campaign",
                   "unit": "usd", "limit": 50_000_000, "spent": 50_120_000,
                   "hard_limit_percent": 100, "suggested_top_up": 10_000_000,
                   "tripped_at_ms": 1_700_000_000_000}
    check lineOf(event) ==
      "Budget limit reached: $50.12 of the $50.00 per campaign limit (campaign)"
    check kindOf(event) == tikQuestion

  test "an approved override names the raise, never its note":
    check lineOf(%*{"type": "budget_override_approved", "override_id": "o-1",
                    "scope": "campaign", "window": "per_campaign",
                    "unit": "usd", "delta": 10_000_000,
                    "new_limit": 60_000_000, "approved_by": "p-12",
                    "reason": "Release week"}) ==
      "Budget raised by $10.00 to $60.00 (per campaign, campaign)"

suite "the turn, the plan and the operator's input":
  test "a completed turn names why it stopped and its tokens":
    check lineOf(%*{"type": "turn_complete", "stop_reason": "end_turn",
                    "input_tokens": 1200, "output_tokens": 340}) ==
      "Turn complete (end turn; 1200 tokens in, 340 out)"
    check lineOf(%*{"type": "turn_complete", "stop_reason": "max_tokens",
                    "input_tokens": 9000, "output_tokens": 4096}) ==
      "Turn complete (max tokens; 9000 tokens in, 4096 out)"

  test "a plan counts its steps":
    check lineOf(%*{"type": "plan", "entries": [
        {"content": "read", "status": "completed"},
        {"content": "edit", "status": "in_progress"},
        {"content": "test", "status": "pending"}]}) ==
      "Plan: 3 steps, 1 done, 1 in progress"

  test "an instruction is named, never echoed":
    let event = %*{"type": "user_input", "content": "rewrite main.nim",
                   "input_type": "text"}
    check lineOf(event) == "Instruction sent"
    check kindOf(event) == tikOperator

  test "an edit still counts its lines":
    check lineOf(%*{"type": "file_edit", "file_path": "src/app.nim",
                    "lines_added": 4, "lines_removed": 2}) ==
      "Edited src/app.nim +4 " & Minus & "2"
