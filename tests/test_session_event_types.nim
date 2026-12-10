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
## 2. EVERY TYPE REACHES THE TIMELINE. One event of each of the 71 types,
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
    check SessionEventTypes.len == 71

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
  test "one item, with a line, for each of the 71 types":
    for entry in SessionEventTypes:
      checkpoint entry.wire
      let items = folded(sampleOf(entry.wire))
      case entry.presentation
      of sepRefinesWait, sepRefinesEvent, sepMetadata:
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

suite "the session's life, accounts, attribution and fleet":
  test "workspace, context and participants":
    check lineOf(%*{"type": "workspace", "status": "ready",
                    "working_copy_mode": "git_worktree",
                    "mount_path": "/work/x"}) ==
      "Workspace ready (git worktree)"
    check lineOf(%*{"type": "context_files", "kind": "added", "totalCount": 12,
                    "files": [{"path": "a.nim"}, {"path": "b.nim"}]}) ==
      "Context: 2 files added (12 in context)"
    check lineOf(%*{"type": "context_files", "kind": "snapshot",
                    "totalCount": 12, "files": []}) == "Context: 12 files"
    check lineOf(%*{"type": "session_started",
                    "associatedAccount": "work-account-7",
                    "associatedProvider": "anthropic"}) ==
      "Session started (anthropic)"
    check lineOf(%*{"type": "session_leadership_migrated",
                    "sourceExecutor": "host-a", "targetExecutor": "host-b",
                    "targetOs": "macos", "flushedSeq": 41}) ==
      "Session leader moved to another executor (macos)"
    check lineOf(%*{"type": "participant", "participant_id": "p-1",
                    "display_name": "Dana", "kind": "collaborator",
                    "transition": "joined", "trust": "trusted"}) ==
      "Participant joined (collaborator)"
    check lineOf(%*{"type": "context_injection", "tag": "participant_joined",
                    "text": "Dana joined the session"}) ==
      "Context injected (participant joined)"
    check lineOf(%*{"type": "session_activity_observation",
                    "name": "session.restart.capture", "payload": "{}"}) ==
      "Observation: session.restart.capture"
    check lineOf(%*{"type": "priority_changed", "from": "normal",
                    "to": "urgent", "by": "user"}) ==
      "Priority normal \xE2\x86\x92 urgent"

  test "accounts, rate limits and LLM traffic, without account names":
    check lineOf(%*{"type": "proxy_credential_rotated", "provider": "anthropic",
                    "triggerStatus": 429, "accountRotatedTo": "acct-9",
                    "upstreamRequestId": "r"}) ==
      "Credentials rotated (anthropic, after 429)"
    check lineOf(%*{"type": "proxy_rate_limit_absorbed", "attempts": 3,
                    "cumulativeWaitMs": 4200, "upstreamRequestId": "r"}) ==
      "Rate limit absorbed: 3 retries, 4.2 s"
    check lineOf(%*{"type": "dispatcher_restarted", "campaignId": "c",
                    "restartSeq": 2}) == "Dispatcher restarted (#2)"
    check lineOf(%*{"type": "session_waiting_for_rate_limit_reset",
                    "account": "acct-9", "mode": "park_dormant",
                    "provider": "openai", "limitWindow": "5h",
                    "resetAtMs": 1, "waitSeconds": 1800}) ==
      "Waiting for a rate limit to reset (openai, 5h window, 1800 s)"
    check lineOf(%*{"type": "session_rate_limit_wait_completed",
                    "account": "acct-9", "outcome": "resumed_same_account"}) ==
      "Rate limit wait ended (resumed same account)"
    check lineOf(%*{"type": "session_account_switched", "fromAccount": "a",
                    "toAccount": "b", "provider": "anthropic",
                    "reason": "the first account hit its weekly limit"}) ==
      "Switched to another account (anthropic)"
    check lineOf(%*{"type": "llm_traffic_cap_reached", "capturedBytes": 1048576,
                    "maxBytes": 1048576, "droppedExchangeId": "x"}) ==
      "LLM traffic capture stopped at 1048576 of 1048576 bytes"
    check lineOf(%*{"type": "proxy_silence", "state": "opened",
                    "class": "awaiting_upstream", "silentMs": 120000,
                    "detail": "POST messages -> 200", "incidentId": "i",
                    "exchangeId": "e", "linkedInterventionId": "",
                    "thresholdMs": 90000}) ==
      "Silent for 120.0 s (awaiting upstream)"
    check lineOf(%*{"type": "proxy_silence", "state": "closed",
                    "class": "awaiting_upstream", "silentMs": 0}) ==
      "Silence ended (awaiting upstream)"
    check lineOf(%*{"type": "investigation_verdict", "verdict": "not_a_stall",
                    "incidentId": "i"}) ==
      "Investigation verdict: not a stall"
    check lineOf(%*{"type": "agent_cache_report", "warm": true,
                    "ttl_secs": 300}) == "Prompt cache warm"
    check lineOf(%*{"type": "llm_usage", "model": "claude-sonnet",
                    "role": "subagent", "requestId": "r", "source": "local_proxy",
                    "account": "acct-9", "estimated": false,
                    "startedAtMs": 0, "completedAtMs": 1}) ==
      "Model usage (claude-sonnet, subagent)"
    check lineOf(%*{"type": "agent_session_report", "agent": "claude",
                    "nativeSessionId": "n", "totalCostMicroUsd": 420000}) ==
      "Agent session report (claude, $0.42 so far)"
    check lineOf(%*{"type": "prevented_halts", "count": 3}) ==
      "Prevented halts: 3"

  test "what the session produced":
    check lineOf(%*{"type": "session_git_commit_attributed",
                    "commit_sha": "0123456789abcdef0123456789abcdef01234567",
                    "lines_added": 10, "lines_removed": 2,
                    "repo_fingerprint": "f", "project_fingerprint": "f"}) ==
      "Commit 0123456 +10 " & Minus & "2"
    check lineOf(%*{"type": "session_pull_request_attributed", "pr_number": 12,
                    "state": "opened", "forge_kind": "github"}) ==
      "Pull request #12 opened (github)"
    check lineOf(%*{"type": "session_pull_request_merge_observed",
                    "pr_number": 12, "evidence": "patch_ids",
                    "forge_kind": "github"}) ==
      "Pull request #12 seen merged (patch ids)"
    check lineOf(%*{"type": "session_pull_request_base_branch", "pr_number": 12,
                    "base_branch": "release/1.2", "forge_kind": "github"}) ==
      "Pull request #12 targets release/1.2"
    check lineOf(%*{"type": "session_repo_inventory_sample",
                    "tracked_code_loc": 12000, "tracked_doc_loc": 3000}) ==
      "Repository size: 12000 lines of code, 3000 of docs"
    check lineOf(%*{"type": "session_deep_research_completed",
                    "provider": "gemini_deep_research", "brief_id": "b"}) ==
      "Deep research completed (gemini deep research)"

  test "the fleet":
    check lineOf(%*{"type": "fleet_fence", "kind": "fence_complete",
                    "fenceId": "f", "durationMs": 1250}) ==
      "Fleet sync completed in 1.3 s"
    check lineOf(%*{"type": "fleet_fence", "kind": "fence_timeout",
                    "fenceId": "f"}) == "Fleet sync timed out"
    check lineOf(%*{"type": "fleet_host", "kind": "host_failed",
                    "host": "mac-mini", "os": "macos", "exitCode": 2}) ==
      "Fleet host mac-mini failed (exit 2)"

  test "metadata is no line":
    for event in [%*{"type": "link_spans", "source": 0, "spans": []},
                  %*{"type": "llm_traffic", "body": "{...}", "chunkCount": 1,
                     "chunkIndex": 0, "exchangeId": "e", "part": "request"},
                  %*{"type": "llm_usage_timing", "requestId": "r",
                     "firstUsageAtMs": 5},
                  %*{"type": "session_git_commit_patch_id", "commit_sha": "c",
                     "patch_id_sha256": "p"},
                  %*{"type": "session_git_commit_message_digest",
                     "commit_sha": "c", "message_digest_sha256": "d"}]:
      check folded(event).len == 0

  test "no line carries an account, a name, injected text or a reason":
    for (event, secret) in [
        (%*{"type": "session_started", "associatedAccount": "work-account-7",
            "associatedProvider": "anthropic"}, "work-account-7"),
        (%*{"type": "participant", "display_name": "Dana", "kind": "owner",
            "transition": "joined"}, "Dana"),
        (%*{"type": "context_injection", "tag": "preamble",
            "text": "You are pairing with Dana"}, "pairing"),
        (%*{"type": "session_account_switched", "toAccount": "acct-b",
            "reason": "weekly limit"}, "weekly"),
        (%*{"type": "session_waiting_for_rate_limit_reset",
            "account": "acct-9", "waitSeconds": 5}, "acct-9")]:
      check secret notin lineOf(event)

suite "agent-harbor 91f9e53a's types, as `ah agent status` words them":
  test "a budget hold cleared":
    check lineOf(%*{"type": "budget_constraint_expired", "scope": "campaign",
                    "window": "per_campaign", "unit": "usd",
                    "timestamp": 1}) ==
      "Budget constraint expired (campaign, per campaign, usd)"

  test "a provider overload hold and an overload resume are warnings":
    let hold = %*{"type": "proxy_overload_hold", "phase": "handed_off",
                  "handoffs": 2, "heldMs": 41_500, "attempts": 3,
                  "retryAfterSecs": 20, "waitedMs": 9000, "outcome": "",
                  "sequenceId": "s", "transport": "rewriting-http"}
    check lineOf(hold) == "Provider overload handed off: 2 hand-offs, held 41.5 s"
    check activityLine(hold).level == "warn"
    check lineOf(%*{"type": "overload_resume", "state": "opened",
                    "reason": "turn_ended_after_handoff", "episodeId": "e",
                    "sequenceId": "s", "handoffs": 2, "heldMs": 41_500}) ==
      "Overload resume opened: turn ended after handoff"
    check lineOf(%*{"type": "overload_resume", "state": "wake", "attempt": 2,
                    "probe": "recovered", "prompted": true, "reason": "",
                    "episodeId": "e", "sequenceId": "s"}) ==
      "Overload resume wake 2: probe recovered, typing the prompt"
    check lineOf(%*{"type": "overload_resume", "state": "closed",
                    "attempts": 1, "reason": "llm_traffic_succeeded",
                    "episodeId": "e", "sequenceId": "s"}) ==
      "Overload resume closed: llm traffic succeeded after 1 wake"
    check activityLine(%*{"type": "overload_resume", "state": "opened",
                          "reason": "r"}).level == "warn"

  test "a command handed to a person names the command, never the agent's reason":
    let handed = %*{"type": "command_handed_to_person", "ts": 1,
                    "command": {"id": "cmd-7", "commandLine": "sudo make install",
                                "reason": "needs the operator's password",
                                "classification": "interactive", "pty": "/p",
                                "lastOutput": ["Password:"]}}
    check lineOf(handed) == "Command handed to a person (cmd-7)"
    check "password" notin lineOf(handed)
    check "sudo" notin lineOf(handed)
    var fold = initTimelineFold()
    discard fold.applyJson(Session, at(handed))
    var facts: seq[(string, string)]
    for fact in fold.detailOf(fold.items[0].id).facts: facts.add (fact.label, fact.value)
    check ("Reason", "needs the operator's password") in facts
    check lineOf(%*{"type": "command_returned", "commandId": "cmd-7",
                    "outcome": "handed_back", "lastOutput": [], "ts": 2}) ==
      "Command returned (cmd-7, handed back)"

  test "a supervision record names its phase and subject":
    check lineOf(%*{"type": "session_supervision",
                    "phase": "recovery_started", "subject": "agent_execution",
                    "cause": "runner_lost", "severity": "warning",
                    "incidentId": "i", "presentationKey": "k",
                    "evidenceKind": "e", "observedExecution": "o",
                    "desiredProgress": "d", "currentEpoch": 2,
                    "previousEpoch": 1, "recoveryGeneration": 1}) ==
      "Supervision: recovery started (agent execution)"

  test "a runner's report and the account handoff are no line":
    check folded(%*{"type": "runner_report", "reportJson": "{}"}).len == 0
    check folded(%*{"type": "session_account_handoff", "handoff": {
      "associated_account": "work-account-7",
      "associated_provider": "anthropic"}}).len == 0

  test "a resume's kind refines the resume it follows, in place":
    var fold = initTimelineFold()
    discard fold.applyJson(Session, %*{"type": "session_resumed",
                                       "deliverer": "operator",
                                       "timestamp": 3_000_000})
    let change = fold.applyJson(Session, %*{"type": "session_resumed_kind",
                                            "kind": "question_pending",
                                            "timestamp": 3_000_000})
    check fold.items.len == 1
    check fold.items[0].line == "Resumed by operator"
    check change.updated == @[fold.items[0].id]
    var facts: seq[(string, string)]
    for fact in fold.detailOf(fold.items[0].id).facts: facts.add (fact.label, fact.value)
    check ("Session resumed kind", "question_pending") in facts

  test "an absorbed rate limit's reason refines that rate limit, matched by its request":
    var fold = initTimelineFold()
    for id in ["r-1", "r-2"]:
      discard fold.applyJson(Session, at(%*{"type": "proxy_rate_limit_absorbed",
        "attempts": 1, "cumulativeWaitMs": 1000, "upstreamRequestId": id}))
    discard fold.applyJson(Session, at(%*{
      "type": "proxy_rate_limit_absorbed_reason", "reason": "overload",
      "upstreamRequestId": "r-1"}))
    check fold.items.len == 2
    check fold.items[0].refined
    check not fold.items[1].refined
    var facts: seq[(string, string)]
    for fact in fold.detailOf(fold.items[0].id).facts: facts.add (fact.label, fact.value)
    check ("Proxy rate limit absorbed reason", "overload") in facts
    check fold.items[0].line == "Rate limit absorbed: 1 retry, 1.0 s"

suite "an approval's summary is in the session's own details":
  test "the expanded approval shows its category and what it would do":
    var fold = initTimelineFold()
    discard fold.applyJson(Session, at(%*{"type": "approval_required",
      "request": "appr-7", "category": "publication.approve",
      "summary": "Publish release 2.0 to the public registry"}))
    check fold.items.len == 1
    let item = fold.items[0]
    # The line, which a fleet row shows too, names the category only.
    check item.line == "Approval required (publication.approve)"
    let detail = fold.detailOf(item.id)
    var facts: seq[(string, string)]
    for fact in detail.facts: facts.add (fact.label, fact.value)
    check ("Category", "publication.approve") in facts
    check ("If approved", "Publish release 2.0 to the public registry") in facts
