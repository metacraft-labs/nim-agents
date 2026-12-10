## The Agent Harbor domain of nim-agents: the session directory and its
## policies, the activity digest, replaying a session to a moment of its
## history, and initiatives with their progress. Signal-free code, tested
## with plain values; no fake server or mock is involved -- every input is the
## JSON Agent Harbor sends, written out here.

import std/[json, strutils, unittest]
import nim_agents/agent_harbor/[fleet_records, session_directory, activity_digest,
                                session_replay, initiatives, operator_actions]

proc live(id: string; source = ""; status = fsRunning): FleetSession =
  FleetSession(id: id, status: status, rawStatus: $status,
               awaitingInput: source.len > 0, awaitingInputSource: source)

suite "wire numbers past every target's int":
  # `int` is 32 bits under JS: `fieldNum(key).int` raises a RangeDefect there on
  # `1e300`, and std/json's `getInt` on an integer such as 10000000000. The
  # readers hold such a number at the bound instead; NaN reads as 0.
  let hi = int(high(int32))
  let lo = int(low(int32))

  test "the readers in activity_words":
    let n = %*{"big": 1e300, "small": -1e300, "edge": 9.3e18,
               "wide": 10000000000.0, "text": "7", "frac": -2.9,
               "p63": 9.223372036854775808e18, "m63": -9.223372036854775808e18,
               "below63": 9.2233720368547748e18}
    # std/json's `%` writes NaN and the infinities as strings, so these
    # JFloat nodes are built directly to reach the float branch.
    n["nan"] = newJFloat(NaN)
    n["inf"] = newJFloat(Inf)
    n["ninf"] = newJFloat(NegInf)
    n["int"] = parseJson("10000000000")
    n["negint"] = parseJson("-10000000000")
    check n["nan"].kind == JFloat and n["inf"].kind == JFloat
    check n.fieldNum("p63") == high(int64)
    check n.fieldNum("m63") == low(int64)
    check n.fieldNum("below63") == 9223372036854774784'i64   # 2^63 - 1024
    check n.fieldNum("inf") == high(int64)
    check n.fieldNum("ninf") == low(int64)
    check n.fieldInt("inf") == hi
    check n.fieldInt("ninf") == lo
    check n.fieldInt("p63") == hi
    check n.fieldInt("m63") == lo
    check n.fieldInt("big") == hi
    check n.fieldInt("small") == lo
    check n.fieldInt("nan") == 0
    check n.fieldInt("int") == hi
    check n.fieldInt("negint") == lo
    check n.fieldInt("text") == 0
    check n.fieldInt("absent") == 0
    check n.fieldInt("frac") == -2
    check n.fieldNum("big") == high(int64)
    check n.fieldNum("small") == low(int64)
    check n.fieldNum("edge") == high(int64)
    check n.fieldNum("nan") == 0
    check n.fieldNum("wide") == 10000000000'i64
    check n.fieldNum("int") == 10000000000'i64
    check n["int"].wireInt == hi
    check n["negint"].wireInt == lo
    check n["big"].wireInt(-1) == -1     # not an integer: the default
    check JsonNode(nil).wireInt(5) == 5
    check parseJson("42").wireInt == 42

  test "a fleet listing, a session and an event history":
    let snapshot = fleetSnapshotFromJson(%*{"total": 1e300,
      "items": [{"id": "s", "agent": {"count": 1e300}}]}, 0)
    check snapshot.total == hi
    check snapshot.sessions[0].agentCount == hi
    check fleetSessionFromJson(%*{"id": "s", "agent": {"count": -1e300}}).agentCount == 1
    check sessionEventHistoryFromJson("s", %*{"total_count": -1e300}).totalCount == lo
    check sessionEventHistoryFromJson("s",
      parseJson("""{"total_count": 10000000000}""")).totalCount == hi

  test "a milestone file's progress":
    let p = milestoneFileProgressFromJson(%*{"path": "m.org",
      "milestones": [{"id": "M1", "deliverables": {"done": 1e300, "total": -1e300},
                      "verifications": {"passing": 1e300, "failing": -1e300,
                                        "pending": 1e300}}],
      "summary": {"totalMilestones": 1e300, "completedMilestones": -1e300,
                  "progressPercent": 1e300}})
    check p.milestones[0].deliverables.done == hi
    check p.milestones[0].deliverables.total == lo
    check p.milestones[0].verifications.passing == hi
    check p.milestones[0].verifications.failing == lo
    check p.milestones[0].verifications.pending == hi
    check p.summary.totalMilestones == hi
    check p.summary.completedMilestones == lo
    check p.summary.progressPercent == hi

suite "effective status":
  test "every wait reads needs input under the WebUI's policy":
    check live("a", "claude-stop-hook").attentionOf(espNeedsInputWins) == saNeedsInput
    check live("a", "a:native-question:3").attentionOf(espNeedsInputWins) == saNeedsInput
    check live("a", "claude-stop-hook").statusLabelOf(espNeedsInputWins) == "needs input"
    # The same word the fleet records' own rule gives (INV-P2-13/14/19).
    check live("a", "claude-stop-hook").statusLabelOf(espNeedsInputWins) ==
      live("a", "claude-stop-hook").effectiveStatusLabel

  test "an ended turn reads idle when the policy keeps it apart":
    check live("a", "claude-stop-hook").attentionOf(espIdlePromptApart) == saIdle
    check live("a", "claude-stop-hook").statusLabelOf(espIdlePromptApart) == "idle"
    # A question is still a question under either policy.
    check live("a", "a:native-question:3").attentionOf(espIdlePromptApart) == saNeedsInput
    check live("a", "a:permission-request:1").inputWaitKind == iwPermission
    check live("a", "settle").statusLabelOf(espIdlePromptApart) == "needs input (estimated)"

  test "paused waits for a person; terminal states never wait":
    check live("a", status = fsPaused).attentionOf(espIdlePromptApart) == saNeedsInput
    var done = live("a", "claude-stop-hook", fsCompleted)
    check done.inputWaitKind == iwNone
    check done.attentionOf(espIdlePromptApart) == saEnded
    check live("a", status = fsCancelled).attentionOf == saFailed
    check live("a", status = fsQueued).attentionOf == saQueued
    check live("a").attentionOf == saRunning

suite "labels":
  test "a withheld prompt falls back to what a person calls the session":
    var session = FleetSession(id: "0123456789abcdef", promptWithheld: true,
                               workspaceName: "orbit-ws-2",
                               branch: "fix/step-count")
    session.prompt = "Fix the step counter\nand its tests"
    check session.titleOf == ("Fix the step counter", lsPrompt)
    # The sources are a policy: a front-end may prefer the branch.
    check session.titleOf([lsBranch, lsPrompt]) == ("fix/step-count", lsBranch)
    check session.titleOf([lsId]) == ("Session 01234567", lsId)

  test "the label chain: prompt, description, name, repository and branch, workspace, then host and id":
    # CTF-M3 slice 3d: a session whose prompt is withheld (181 of the newest
    # 200 on a local daemon carried only `workspace.host`, 2026-11-27) never
    # shows a bare id.
    var session = FleetSession(id: "0123456789abcdef", promptWithheld: true)
    check session.titleOf == ("Session 01234567", lsId)
    session.host = "xps-nixos"
    check session.titleOf == ("xps-nixos · 01234567", lsId)
    session.workspaceName = "orbit-ws-2"
    check session.titleOf == ("orbit-ws-2", lsWorkspace)
    session.branch = "fix/step-count"
    check session.titleOf == ("fix/step-count", lsRepository)
    session.repoUrl = "https://github.com/acme/orbit.git"
    check session.titleOf == ("orbit · fix/step-count", lsRepository)
    session.branch = ""
    check session.titleOf == ("orbit", lsRepository)
    session.branch = "fix/step-count"
    session.name = "propagator"
    check session.titleOf == ("propagator", lsName)
    session.description = "  Propagate the step count\nto the summary  "
    check session.titleOf == ("Propagate the step count", lsDescription)
    session.prompt = "Fix the step counter"
    check session.titleOf == ("Fix the step counter", lsPrompt)

  test "a session's description comes from the listing":
    let session = fleetSessionFromJson(parseJson("""{"id": "s1",
      "status": "running", "description": "Nightly flake hunt",
      "workspace": {"host": "xps-nixos"}, "withheld": ["prompt"]}"""))
    check session.description == "Nightly flake hunt"
    check session.titleOf == ("Nightly flake hunt", lsDescription)

  test "front-end ids read as names, unknown ones as they are":
    check originLabel("cli") == "CLI"
    check originLabel("webui") == "WebUI"
    check originLabel("ah-tui") == "TUI"
    check originLabel("codetracer") == "CodeTracer"
    check originLabel("my-extension") == "my-extension"
    check originLabel("") == ""
    check originShortLabel("webui") == "Web"
    check originShortLabel("codetracer") == "CT"
    check originShortLabel("my-extension") == "my-ext"

  test "the proposed origin and plan fields decode from the wire":
    let s = fleetSessionFromJson(parseJson("""{"id":"s1","status":"running",
      "origin_front_end":"tui","plan":{"id":"p1","path":"milestones/P.milestones.org"}}"""))
    check s.originFrontEnd == "tui"
    check s.planId == "p1"
    check fleetSessionFromJson(parseJson("""{"id":"s2","plan":"p2"}""")).planId == "p2"
    check fleetSessionFromJson(parseJson("""{"id":"s3"}""")).planId == ""

suite "the session directory":
  test "a listing keeps known sessions in place and appends new ones by creation":
    var dir = initSessionDirectory()
    dir.replaceAll([FleetSession(id: "b", createdAtMs: 2), FleetSession(id: "a", createdAtMs: 1)])
    check dir.sessions[0].id == "a"
    check dir.sessions[1].id == "b"
    dir.replaceAll([FleetSession(id: "c", createdAtMs: 0), FleetSession(id: "b", createdAtMs: 2),
                    FleetSession(id: "a", createdAtMs: 1)])
    # `c` is the oldest, but tabs already shown do not move for it.
    check dir.sessions[0].id == "a"
    check dir.sessions[1].id == "b"
    check dir.sessions[2].id == "c"
    dir.replaceAll([FleetSession(id: "c")])
    check dir.len == 1
    check dir.find("a") == -1

  test "lifecycle frames add, update and remove sessions":
    var dir = initSessionDirectory()
    let frames = parseLifecycleSse(
      "event: lifecycle\ndata: {\"kind\":\"session_created\",\"sessionId\":\"s1\",\"status\":\"queued\",\"agent\":\"claude\"}\n\n" &
      "event: lifecycle\ndata: {\"kind\":\"session_status_changed\",\"sessionId\":\"s1\",\"status\":\"running\"}\n\n" &
      "event: lifecycle\ndata: {\"kind\":\"session_status_changed\",\"sessionId\":\"s1\",\"status\":\"running\"}\n\n" &
      "event: lifecycle\ndata: {\"kind\":\"session_completed\",\"sessionId\":\"s1\",\"status\":\"failed\",\"at\":\"2026-11-03T06:42:42Z\"}\n\n" &
      "event: caught_up\ndata: {}\n\n")
    check dir.applyFrame(frames[0])
    check dir.sessions[0].status == fsQueued
    check dir.applyFrame(frames[1])
    check dir.sessions[0].status == fsRunning
    check not dir.applyFrame(frames[2])   # nothing changed
    check dir.applyFrame(frames[3])
    check dir.sessions[0].status == fsFailed
    check dir.sessions[0].endedAtMs > 0
    check dir.applyFrame(frames[4])
    check dir.caughtUp
    check dir.applyFrame(LifecycleFrame(event: "lifecycle", kind: "session_removed",
                                        sessionId: "s1"))
    check dir.len == 0

  test "a resync frame marks the directory until the next listing":
    var dir = initSessionDirectory()
    check dir.applyFrame(LifecycleFrame(event: "resync"))
    check dir.resyncing
    dir.replaceAll([FleetSession(id: "x")])
    check not dir.resyncing

  test "one feed frame decodes as the capture reader decodes it":
    # Frames as a real `ah server` (0.6.17-dev, 2026-11-27) sent them; the
    # live source hands each frame's event, data and id to lifecycleFrameOf.
    const created = "{\"kind\":\"session_created\",\"sessionId\":\"5a7e0c1d\"," &
      "\"status\":\"queued\",\"agent\":\"acp\",\"repo\":\"file:///tmp/r\"," &
      "\"at\":\"2026-11-27T05:20:42.357983498Z\"}"
    const resync = "{\"cursor\":\"ec97071de8b44550-0\",\"reason\":\"no_cursor\"}"
    const caughtUp = "{\"cursor\":\"ec97071de8b44550-3\",\"replayed\":2}"
    let a = lifecycleFrameOf("lifecycle", created, "ec97071de8b44550-1")
    check a.event == "lifecycle"
    check a.kind == "session_created"
    check a.sessionId == "5a7e0c1d"
    check a.status == "queued"
    check a.agent == "acp"
    check a.cursor == "ec97071de8b44550-1"
    check a.atMs > 0
    # A frame without an id takes its cursor from its data.
    let r = lifecycleFrameOf("resync", resync, "")
    check r.event == "resync"
    check r.reason == "no_cursor"
    check r.cursor == "ec97071de8b44550-0"
    let c = lifecycleFrameOf("caught_up", caughtUp, "")
    check c.cursor == "ec97071de8b44550-3"
    # An event name left out reads as `message`; undecodable data keeps the
    # frame with its event and cursor and no fields.
    check lifecycleFrameOf("", created, "x").event == "message"
    let bad = lifecycleFrameOf("lifecycle", "not json", "e-9")
    check bad.kind == ""
    check bad.cursor == "e-9"
    # The capture reader decodes through the same procedure.
    check parseLifecycleSse("event: lifecycle\ndata: " & created &
      "\nid: ec97071de8b44550-1\n\n") == @[a]
    check parseLifecycleSse("event: resync\ndata: " & resync & "\n\n") == @[r]

  test "attention order puts the sessions that need a person first":
    let sessions = [
      FleetSession(id: "ended", status: fsCompleted, updatedAtMs: 50),
      live("idle", "claude-stop-hook"),
      FleetSession(id: "run-old", status: fsRunning, updatedAtMs: 1),
      FleetSession(id: "run-new", status: fsRunning, updatedAtMs: 9),
      live("asks", "a:native-question:1")]
    var policy = defaultSessionPolicy()
    var ids: seq[string]
    for i in orderedIndexes(sessions, policy): ids.add sessions[i].id
    check ids == @["idle", "asks", "run-new", "run-old", "ended"] or
          ids == @["asks", "idle", "run-new", "run-old", "ended"]
    policy.status = espIdlePromptApart
    ids.setLen 0
    for i in orderedIndexes(sessions, policy): ids.add sessions[i].id
    check ids == @["asks", "idle", "run-new", "run-old", "ended"]
    # Launch order keeps the given order whatever the states.
    ids.setLen 0
    for i in orderedIndexes(sessions, tabStripSessionPolicy()): ids.add sessions[i].id
    check ids == @["ended", "idle", "run-old", "run-new", "asks"]

  test "a session can be moved, and only to a place that exists":
    var dir = initSessionDirectory()
    dir.replaceAll([FleetSession(id: "a", createdAtMs: 1), FleetSession(id: "b", createdAtMs: 2),
                    FleetSession(id: "c", createdAtMs: 3)])
    check dir.moveSession("c", 0)
    check dir.sessions[0].id == "c"
    check dir.find("a") == 1
    check not dir.moveSession("c", 0)
    check dir.moveSession("c", 99)
    check dir.sessions[^1].id == "c"
    check not dir.moveSession("nope", 0)

  test "grouping by plan keeps the plans' order and every session once":
    let sessions = [FleetSession(id: "1", planId: "p2"), FleetSession(id: "2"),
                    FleetSession(id: "3", planId: "p1"), FleetSession(id: "4", planId: "p9"),
                    FleetSession(id: "5", planId: "p2")]
    let groups = groupByPlan(sessions, [0, 1, 2, 3, 4], ["p1", "p2", "p3"])
    check groups.len == 5
    check groups[0].planId == "p1" and groups[0].indexes == @[2]
    check groups[1].planId == "p2" and groups[1].indexes == @[0, 4]
    check groups[2].planId == "p3" and groups[2].indexes.len == 0   # a plan with no session
    check groups[3].planId == "p9" and groups[3].indexes == @[3]    # a plan not named first
    check groups[4].planId == "" and groups[4].indexes == @[1]      # launched for none
    var total = 0
    for g in groups: total += g.indexes.len
    check total == sessions.len

suite "durations":
  test "a duration under a second is not shown":
    check durationLabel(1_000_000, 1_000_400) == ""
    check durationLabel(1_000_000, 1_001_000) == "1s"
    check durationLabel(1_000_000, 1_000_000 + 65 * 60_000) == "1h 05m"

suite "the activity digest":
  test "repeats collapse wherever they occur, counted":
    let a = FleetActivity(kind: fakResumed, text: "Resumed by human")
    let b = FleetActivity(kind: fakAwaitingInput, text: "Waiting for input (claude stop hook)")
    let digest = digestActivity([b, a, a, a, b], arNewest)
    check digest.len == 2
    check digest[0].lineText == "Waiting for input (claude stop hook) \xC3\x972"
    check digest[1].lineText == "Resumed by human \xC3\x973"

  test "the most informative recent event comes first":
    let events = [
      FleetActivity(kind: fakLog, level: "info", text: "assistant: wrote the migration", timestampMs: 1),
      FleetActivity(kind: fakResumed, text: "Resumed by human", timestampMs: 2),
      FleetActivity(kind: fakAwaitingInput, text: "Waiting for input (claude stop hook)", timestampMs: 3),
      FleetActivity(kind: fakStatus, text: "Status: running", timestampMs: 4)]
    let digest = digestActivity(events)
    check digest[0].text == "assistant: wrote the migration"
    check digest[0].informative
    check not digest[^1].informative
    # Recency alone would put the status line first.
    check digestActivity(events, arNewest)[0].text == "Status: running"

  test "status lines are left out where the row shows the status":
    let events = [FleetActivity(kind: fakStatus, text: "Status: running"),
                  FleetActivity(kind: fakStatus, text: "Status: failed"),
                  FleetActivity(kind: fakResumed, text: "Resumed by unknown")]
    # Repeating the shown status, or contradicting it with an older one.
    check digestActivity(events, currentStatus = "failed").len == 1
    check digestActivity(events, currentStatus = "failed")[0].text == "Resumed by unknown"
    check digestActivity(events).len == 3

  test "an error outranks everything; a scrubbed line says nothing":
    let digest = digestActivity([
      FleetActivity(kind: fakLog, level: "error", text: "Failed to start: auth"),
      FleetActivity(kind: fakQuestion, text: "Asked a single-choice question"),
      FleetActivity(kind: fakLog, level: "error", text: "[scrubbed: quoted prompt text]")])
    check digest.len == 2
    check digest[0].text == "Failed to start: auth"

  test "a wait's kind has no words: no line in a digest or a listing":
    # Agent Harbor sends the wait's kind (`session_awaiting_input_kind`)
    # right after the wait, with its request; it is part of the wait's line.
    const words = "Waiting for input (claude stop hook)"
    let wait = %*{"type": "session_awaiting_input",
                  "request": "claude-stop-hook", "timestamp": 1}
    let kind = %*{"type": "session_awaiting_input_kind",
                  "request": "claude-stop-hook", "kind": "turn_ended",
                  "timestamp": 2}
    check activityLine(kind).text == ""
    check activityLine(kind).kind == fakAwaitingInput
    check activityLine(kind).eventType == "session_awaiting_input_kind"
    check informationRank(activityFromJson(kind)) == 0
    let lines = [activityFromJson(wait), activityFromJson(kind)]
    check digestActivity(lines).len == 1
    check digestActivity(lines)[0].lineText == words
    # A listing's recent events leave it out, as a folded session's do.
    let listed = fleetSessionFromJson(%*{"id": "s", "status": "running",
      "awaiting_input": true, "awaiting_input_source": "claude-stop-hook",
      "recent_events": [wait, kind]})
    check listed.recent.len == 1
    check listed.recent[0].text == words
    check sessionDigest(listed).len == 1
    check sessionDigest(listed)[0].text == words

  test "an answered question gives way to the answer and what followed it":
    # A running session that asked, was answered and went on: the question
    # no longer says what the session is doing, so the work after the
    # answer leads, and the question ranks last (it only records what was
    # asked). Before the answer, the question leads.
    let asked = FleetActivity(kind: fakQuestion, text: "Asked a single-choice question",
                              timestampMs: 1)
    let answer = FleetActivity(kind: fakUserInput, text: "Instruction sent", timestampMs: 2)
    let lint = FleetActivity(kind: fakToolUse, text: "Ran just lint", timestampMs: 3)
    let said = FleetActivity(kind: fakLog, level: "info",
                             text: "assistant: The config format is TOML.", timestampMs: 3)
    let waiting = digestActivity([FleetActivity(kind: fakToolUse, text: "Ran just test",
                                                timestampMs: 0), asked])
    check waiting[0].text == "Asked a single-choice question"
    check waiting[0].informative
    let after = digestActivity([asked, answer, lint], currentStatus = "running")
    check after.len == 3
    check after[0].text == "Ran just lint"
    check after[1].text == "Instruction sent"
    check after[2].text == "Asked a single-choice question"
    check not after[2].informative
    check after[2].rank == AnsweredQuestionRank
    # Right at the answer, the answer itself leads.
    check digestActivity([asked, answer])[0].text == "Instruction sent"
    # An assistant line after the answer leads too.
    check digestActivity([asked, answer, said])[0].text == said.text
    # The session resumed answers it as well.
    let resumed = FleetActivity(kind: fakResumed, text: "Resumed by human", timestampMs: 2)
    check digestActivity([asked, resumed, lint])[0].text == "Ran just lint"
    # Asked again after an earlier answer: the newest question waits, and
    # leads, merged with the answered one of the same words.
    let again = digestActivity([asked, answer, lint,
      FleetActivity(kind: fakQuestion, text: "Asked a single-choice question",
                    timestampMs: 4)])
    check again[0].text == "Asked a single-choice question"
    check again[0].count == 2
    check again[0].informative

suite "replaying a session to a moment":
  let history = parseJson("""{"events":[
    {"type":"status","status":"completed","timestamp":10000000},
    {"type":"log","level":"info","message":"assistant: Done.","timestamp":10000000},
    {"type":"tool_use","status":"started","tool_name":"runCmd","tool_args":{"command":"make test"},"timestamp":2000000},
    {"type":"log","level":"info","message":"agent question (Claude Code): tool=AskUserQuestion","timestamp":0},
    {"type":"user_input","content":"private words","timestamp":0},
    {"type":"status","status":"running","timestamp":0},
    {"type":"status","status":"queued","timestamp":0}]}""")
  let events = eventsOldestFirst(history)
  let listed = FleetSession(id: "s1", prompt: "Add authentication", status: fsCompleted)

  test "the events come oldest first, and the question is found":
    check events[0]{"status"}.getStr == "queued"
    check questionIndexes(events) == @[3]

  test "right after the question the session waits for its answer":
    let s = listed.sessionAt(events, 4, 1_000_000)
    check s.status == fsRunning
    check s.awaitingInput
    check s.inputWaitKind == iwQuestion
    # The logged question reads as a question (activityFromJson).
    check s.recent[^1].kind == fakQuestion
    check s.recent[^1].text.startsWith("Asked a question (")
    check s.prompt == "Add authentication"

  test "after the answer it runs, and at the end it is what was listed":
    let running = listed.sessionAt(events, 5, 1_000_000)
    check running.status == fsRunning
    check not running.awaitingInput
    check running.recent[^1].text == "Ran make test"
    check running.updatedAtMs == 1_000_000 + 2000
    let ended = listed.sessionAt(events, events.len, 1_000_000)
    check ended.status == fsCompleted
    check ended.endedAtMs == 1_000_000 + 10000
    check ended.recent.len == ReplayRecentLimit

  test "an instruction's own words are never echoed":
    check activityFromJson(events[2]).text == "Instruction sent"
    check "private" notin activityFromJson(events[2]).text

  test "an agent's logged question reads as a question, not a tool name":
    let asked = activityFromJson(%*{"type": "log", "level": "info",
      "message": "agent question (Claude Code): tool=AskUserQuestion"})
    check asked.kind == fakQuestion
    check asked.text == "Asked a question (Claude Code)"
    let other = activityFromJson(%*{"type": "log", "level": "info",
      "message": "agent question without an agent"})
    check other.kind == fakLog
    check other.text == "agent question without an agent"

const plan = """#+TITLE: Storage Layer Milestones

* Document
  :PROPERTIES:
  :current_milestone: SL-M2
  :status: in_progress
  :last_updated: 2026-01-14
  :executive_summary: The cache moves to the new store; the data model is done.
  :END:

* Introduction
** Notes: not a milestone
   :status: completed

* Milestones

** SL-M1: Data model
   :PROPERTIES:
   :status: completed
   :END:

*** Deliverables
    - [x] Schema written
    - [X] Migration written

*** Verification
    - test_name: test_schema
      status: passing
    - test_name: test_migration
      status: passing 2026-01-10 at abc123

** SL-M2: Cache on the store
   :PROPERTIES:
   :status: in_progress
   :END:

*** Deliverables
    - [x] Reads
    - [ ] Writes
    - [ ] Eviction

*** Verification
    - test_name: test_reads
      status: failing
    - test_name: test_writes
      status: pending

** SL-M3: Rollout
   :PROPERTIES:
   :status: blocked
   :END:

*** Deliverables
    - [ ] Flag flipped
"""

suite "plan progress":
  # A session's progress is the latest plan it reported: its steps, done of
  # all. The plan events are written as Agent Harbor's history sends them.
  proc plan(statuses: openArray[string]; update = false): JsonNode =
    var entries = newJArray()
    for i, status in statuses:
      entries.add %*{"content": "step " & $i, "status": status}
    %*{"type": "plan", "is_update": update, "entries": entries, "timestamp": 0}

  test "a plan event's steps are counted once, for its line and its progress":
    let e = plan(["completed", "completed", "in_progress", "pending"], update = true)
    check planStepsOf(e) == PlanSteps(total: 4, done: 2, active: 1)
    check activityFromJson(e).text == "Plan updated: 4 steps, 2 done, 1 in progress"
    check planStepsOf(%*{"type": "plan"}) == PlanSteps()
    check planStepsOf(%*{"type": "plan", "entries": "not a list"}) == PlanSteps()

  test "the latest plan wins, whole; no plan is unknown progress":
    check planProgressOf([]) == PlanProgress()
    check planProgressOf([%*{"type": "status", "status": "running"}]).total == 0
    let history = [plan(["pending", "pending", "pending"]),
                   %*{"type": "status", "status": "running"},
                   plan(["completed", "in_progress"], update = true)]
    check planProgressOf(history) == PlanProgress(done: 1, total: 2)
    check planProgressOf(history[0 .. 1]) == PlanProgress(done: 0, total: 3)

  test "a folded history carries the plan progress, and a replay starts with none":
    let history = [%*{"type": "status", "status": "running", "timestamp": 0},
                   plan(["completed", "pending", "pending"]),
                   plan(["completed", "completed", "pending"], update = true)]
    let listed = FleetSession(id: "s", planDone: 9, planTotal: 9)
    let atStart = listed.sessionAt(history, 1, 0)
    check (atStart.planDone, atStart.planTotal) == (0, 0)
    let atFirst = listed.sessionAt(history, 2, 0)
    check (atFirst.planDone, atFirst.planTotal) == (1, 3)
    let atEnd = listed.sessionAt(history, 3, 0)
    check (atEnd.planDone, atEnd.planTotal) == (2, 3)
    # One event at a time (a live fleet's step) reads the same.
    var live = FleetSession(id: "s", status: fsRunning)
    for i, e in history: live.foldEvent(e, i + 1, 0)
    check (live.planDone, live.planTotal) == (2, 3)

suite "initiatives":
  test "a plan's progress is what the server computes":
    let p = parseMilestoneFile("Storage.milestones.org", plan)
    check p.title == "Storage Layer Milestones"
    check p.currentMilestone == "SL-M2"
    # The server takes any `:status:` outside a milestone as the document's,
    # the last one winning: here the prose heading's under Introduction.
    check p.status == "completed"
    check p.lastUpdated == "2026-01-14"
    check p.milestones.len == 3    # `Notes:` is not under `* Milestones`
    check p.milestones[0].deliverables == DeliverableCounts(done: 2, total: 2)
    # Only the bare word counts, as the server counts it: the dated
    # `passing 2026-01-10 at abc123` is none of the three.
    check p.milestones[0].verifications == VerificationCounts(passing: 1)
    check p.milestones[1].deliverables == DeliverableCounts(done: 1, total: 3)
    check p.milestones[1].verifications == VerificationCounts(failing: 1, pending: 1)
    check p.milestones[2].status == "blocked"
    check p.summary.totalMilestones == 3
    check p.summary.completedMilestones == 1
    check p.summary.progressPercent == 33
    check p.summary.currentMilestoneTitle == "Cache on the store"
    check planExecutiveSummary(plan) == "The cache moves to the new store; the data model is done."

  test "milestone ids are told from prose headings":
    check isMilestoneId("M0")
    check isMilestoneId("CTF-P2")
    check isMilestoneId("F.13")
    check isMilestoneId("M17B")
    check not isMilestoneId("Notes")
    check not isMilestoneId("Step 1")
    check not isMilestoneId("lower-M1")

  test "counts by status and the groups in display order":
    let p = parseMilestoneFile("S", plan)
    let counts = statusCounts(p)
    check counts[mscCompleted] == 1
    check counts[mscInProgress] == 1
    check counts[mscBlocked] == 1
    let groups = milestonesByStatus(p)
    check groups.len == 3
    check groups[0].status == mscInProgress
    check groups[^1].status == mscCompleted
    check verificationTotals(p) == VerificationCounts(passing: 1, failing: 1, pending: 1)

  test "a progress event changes each count once":
    var p = parseMilestoneFile("S", plan)
    check p.applyMilestoneStatus("SL-M2", "completed")
    check p.summary.completedMilestones == 2
    check p.summary.progressPercent == 67
    check statusCounts(p)[mscInProgress] == 0
    check not p.applyMilestoneStatus("SL-M2", "completed")   # repeated
    check p.summary.completedMilestones == 2
    check not p.applyMilestoneStatus("SL-M9", "completed")   # unknown
    # The current milestone completed: the next one not completed is current.
    check p.currentMilestone == "SL-M3"
    check p.summary.currentMilestoneTitle == "Rollout"
    var q = parseMilestoneFile("S", plan)
    check q.applyMilestoneStatus("SL-M2", "completed", advanceCurrent = false)
    check q.currentMilestone == "SL-M2"

  test "an initiative survives the proposed wire shape":
    var initiative = Initiative(id: "storage", title: "Storage layer",
      repository: "orbit-labs/store", planPath: "Storage.milestones.org",
      manager: "sl-manager", executiveSummary: planExecutiveSummary(plan),
      sessionIds: @["s1", "s2"], progress: parseMilestoneFile("Storage.milestones.org", plan))
    let back = initiativeFromJson(initiative.toJson)
    check back == initiative
    let listed = initiativesFromJson(%*{"items": [initiative.toJson,
      {"id": "bare", "sessions": [{"id": "s9"}],
       "progress": {"title": "Bare Milestones", "milestones": []}}]})
    check listed.len == 2
    check listed[1].sessionIds == @["s9"]
    check listed[1].title == "Bare Milestones"
    check listed[1].progress.summary.totalMilestones == 0

suite "initiative state and the inbox":
  test "an initiative's state: needing a person outranks working":
    check initiativeStateOf([saRunning, saNeedsInput, saEnded], 0) == isNeedsInput
    check initiativeStateOf([saRunning, saEnded], 1) == isWorking
    check initiativeStateOf([saEnded, saIdle], 1) == isBlocked
    check initiativeStateOf([saEnded, saIdle], 0) == isIdle
    # Nothing running: idle while the plan has work left, ended once done.
    check initiativeStateOf([saEnded, saFailed], 0) == isIdle
    check initiativeStateOf([saEnded, saFailed], 0, planDone = true) == isEnded
    check initiativeStateOf(newSeq[SessionAttention](), 0) == isIdle
    check planDone(3, 3)
    check not planDone(2, 3)
    check not planDone(0, 0)

  test "Next walks the waiting sessions, blocked first, longest waiting first":
    var a = live("a", "a:native-question:1"); a.updatedAtMs = 30
    var b = live("b", "claude-stop-hook"); b.updatedAtMs = 10
    var c = live("c", "c:native-question:1"); c.updatedAtMs = 20
    let d = FleetSession(id: "d", status: fsRunning)
    let sessions = [a, b, c, d]
    let order = inboxOrder(sessions)
    check order == @[2, 0, 1]            # c, a (questions), then b (ended turn)
    check inboxStep(order, 2, 1) == 0
    check inboxStep(order, 1, 1) == 2    # wraps
    check inboxStep(order, 2, -1) == 1
    check inboxStep(order, 3, 1) == 2    # from a session not in the inbox
    check inboxStep(newSeq[int](), 0, 1) == -1

  test "input delivered: a waiting session runs again, once":
    var dir = initSessionDirectory()
    dir.replaceAll([live("w", "claude-stop-hook"), FleetSession(id: "r", status: fsRunning)])
    check dir.resumeSession("w")
    check dir.sessions[0].attentionOf(espIdlePromptApart) == saRunning
    check not dir.resumeSession("w")
    check not dir.resumeSession("r")
    check not dir.resumeSession("nope")

suite "test-run and trace actions":
  # The four writes of the Tests panel and agent panes. Their routes are only
  # proposed, so `routeOf` answers ("", ""); the ids travel in `params`.
  let start = startTestRun("sess-1", @["pytest/a::t1", "cargo/b"],
                           @["arch.x86_64+os.linux", "arch.aarch64+os.macos"],
                           "failing", "certified", server = "ah-1")

  test "starting a run: tests in choices, platforms and options in params":
    check start.kind == oaStartTestRun
    check $start.kind == "start-test-run"
    check start.sessionId == "sess-1"
    check start.choices == @["pytest/a::t1", "cargo/b"]
    check start.params == @[("platform", "arch.x86_64+os.linux"),
                            ("platform", "arch.aarch64+os.macos"),
                            ("record", "failing"), ("reuse", "certified")]
    check routeOf(start) == ("", "")
    check $start == "start-test-run server=ah-1 session=sess-1 " &
      "choices=pytest/a::t1,cargo/b platform=arch.x86_64+os.linux " &
      "platform=arch.aarch64+os.macos record=failing reuse=certified"

  test "the same start pressed twice is one target, in any order; another is not":
    check targetOf(start) ==
      "testrun:ah-1:sess-1:\"cargo/b\",\"pytest/a::t1\":" &
      "\"arch.aarch64+os.macos\",\"arch.x86_64+os.linux\""
    let again = startTestRun("sess-1", @["cargo/b", "pytest/a::t1"],
                             @["arch.aarch64+os.macos", "arch.x86_64+os.linux"],
                             "failing", "certified", server = "ah-1")
    check targetOf(again) == targetOf(start)
    # Recording the same tests on the same platforms waits for the run.
    check targetOf(startTestRun("sess-1", @["pytest/a::t1", "cargo/b"],
      @["arch.x86_64+os.linux", "arch.aarch64+os.macos"], "all", "never",
      server = "ah-1")) == targetOf(start)
    # Another test, another platform, another session or server: its own.
    check targetOf(startTestRun("sess-1", @["pytest/a::t1"],
      @["arch.x86_64+os.linux", "arch.aarch64+os.macos"], "failing", "certified",
      server = "ah-1")) != targetOf(start)
    check targetOf(startTestRun("sess-1", @["pytest/a::t1", "cargo/b"],
      @["arch.x86_64+os.linux"], "failing", "certified", server = "ah-1")) != targetOf(start)
    check targetOf(startTestRun("sess-2", @["pytest/a::t1", "cargo/b"],
      @["arch.x86_64+os.linux", "arch.aarch64+os.macos"], "failing", "certified",
      server = "ah-1")) != targetOf(start)
    check targetOf(startTestRun("sess-1", @["pytest/a::t1", "cargo/b"],
      @["arch.x86_64+os.linux", "arch.aarch64+os.macos"], "failing", "certified",
      server = "ah-2")) != targetOf(start)
    # An id holding the separator is not two ids: two different requests
    # never share a target.
    check targetOf(startTestRun("sess-1", @["pytest/t[a,b]"], @["os.linux"], "none",
                                "certified", server = "ah-1")) !=
      targetOf(startTestRun("sess-1", @["pytest/t[a", "b]"], @["os.linux"], "none",
                            "certified", server = "ah-1"))
    check targetOf(startTestRun("sess-1", @["a"], @["os.linux,os.macos"], "none",
                                "certified", server = "ah-1")) !=
      targetOf(startTestRun("sess-1", @["a"], @["os.linux", "os.macos"], "none",
                            "certified", server = "ah-1"))
    # Never the target of another kind of action on the same session.
    check targetOf(start) != targetOf(stopSession("sess-1", server = "ah-1"))

  test "cancelling a run: one target per run":
    let cancel = cancelTestRun("run-9", server = "ah-1")
    check cancel.kind == oaCancelTestRun
    check $cancel.kind == "cancel-test-run"
    check routeOf(cancel) == ("", "")
    check targetOf(cancel) == "cancel:ah-1:run-9"
    check targetOf(cancelTestRun("run-9", sessionId = "sess-1", server = "ah-1")) ==
      targetOf(cancel)
    check targetOf(cancelTestRun("run-10", server = "ah-1")) != targetOf(cancel)
    check $cancel == "cancel-test-run server=ah-1 test-run=run-9"

  test "opening and downloading a trace: one target per trace, apart from each other":
    let opened = openTraceReplay("tr-1", sessionId = "sess-1", server = "ah-1")
    let download = downloadTrace("tr-1", server = "ah-1")
    check opened.kind == oaOpenTraceReplay
    check $opened.kind == "open-trace-replay"
    check download.kind == oaDownloadTrace
    check $download.kind == "download-trace"
    check routeOf(opened) == ("", "")
    check routeOf(download) == ("", "")
    check targetOf(opened) == "replay:ah-1:tr-1"
    check targetOf(openTraceReplay("tr-1", server = "ah-1")) == targetOf(opened)
    check targetOf(download) == "download:ah-1:tr-1"
    check targetOf(download) != targetOf(opened)
    check targetOf(openTraceReplay("tr-2", server = "ah-1")) != targetOf(opened)
    check $opened == "open-trace-replay server=ah-1 session=sess-1 trace=tr-1"
    check $download == "download-trace server=ah-1 trace=tr-1"

  test "the four kinds come after every earlier kind, which keep their names":
    check ord(oaStartTestRun) == ord(oaDecideSuggestion) + 1
    check ord(oaDownloadTrace) == ord(oaDecideSuggestion) + 4
    check $oaDecideSuggestion == "decide-suggestion"

const edgePlan = """#+TITLE: Edge Plan

* Document
  :current_milestone: M2

* Milestones

** M1: First
   :PROPERTIES:
   :status: planned
   :END:

** M0b: Lettered
   :PROPERTIES:
   :status: done
   :END:

*** deliverables
    - [x] one
    - [ ] two

*** Verification
    - status: passing
    - status: failing
    - status: failing
    - test_name: t
      status: pending

*** Notes
    - status: passing

** M2: Current
   :PROPERTIES:
   :status: in_progress
   :END:

** M3: Next

* Archive
  :status: archived

** M9: Archived milestone
   :status: completed
"""

suite "initiatives: the parser's edges":
  test "only headings under * Milestones count, and a later top heading ends the last one":
    let p = parseMilestoneFile("Edge.milestones.org", edgePlan)
    var ids: seq[string]
    for m in p.milestones: ids.add m.id
    check ids == @["M1", "M0b", "M2", "M3"]
    # The `:status:` lines under `* Archive` are the document's, not M3's;
    # the last one wins (M9 is no milestone there).
    check p.status == "completed"
    check p.milestones[3].status == "planned"     # no `:status:` of its own

  test "a plan with no * Milestones section counts every milestone heading":
    let p = parseMilestoneFile("p", """* Phase A
** A1: Start
   :status: completed
* Phase B
** B1: Finish
""")
    var ids: seq[string]
    for m in p.milestones: ids.add m.id
    check ids == @["A1", "B1"]
    check p.summary.progressPercent == 50

  test "a plan with no document status, and one with no milestone":
    check parseMilestoneFile("p", "* Milestones\n** M1: x\n").status == "unknown"
    let empty = parseMilestoneFile("p", "")
    check empty.summary.totalMilestones == 0
    check empty.summary.progressPercent == 0

  test "sub-headings in any case; verification entries as list items; other sections not counted":
    let m = parseMilestoneFile("p", edgePlan).milestones[1]
    check m.deliverables == DeliverableCounts(done: 1, total: 2)
    check m.verifications == VerificationCounts(passing: 1, failing: 2, pending: 1)
    check verificationTotals(parseMilestoneFile("p", edgePlan)) ==
      VerificationCounts(passing: 1, failing: 2, pending: 1)

  test "only `completed` completes a milestone in the summary, though `done` reads as completed":
    let p = parseMilestoneFile("p", edgePlan)
    check p.milestones[1].status == "done"
    check classOf("done") == mscCompleted
    check statusCounts(p)[mscCompleted] == 1
    check p.summary.completedMilestones == 0
    check p.summary.progressPercent == 0

  test "the executive summary is read before * Milestones only":
    check planExecutiveSummary("* Milestones\n  :executive_summary: late\n") == ""

  test "more milestone ids":
    check isMilestoneId("M0b")
    check not isMilestoneId("-M1")
    check not isMilestoneId("M1.5")
    check not isMilestoneId("M1_x")

  test "status classes: hyphens, case, active and none":
    check classOf("in-progress") == mscInProgress
    check classOf("Active") == mscInProgress
    check classOf("") == mscPlanned
    check classOf("Partially Completed") == mscPartial
    check classOf("shelved") == mscOther

suite "initiatives: progress events and the current milestone":
  test "completing a milestone that is not current leaves current where it is":
    var p = parseMilestoneFile("p", edgePlan)
    check p.applyMilestoneStatus("M1", "completed")
    check p.currentMilestone == "M2"
    check p.summary.currentMilestoneTitle == "Current"

  test "current moves forward in plan order, never back to an earlier milestone":
    var p = parseMilestoneFile("p", edgePlan)
    check p.applyMilestoneStatus("M2", "completed")
    check p.currentMilestone == "M3"     # not M1, planned but earlier
    check p.summary.currentMilestoneTitle == "Next"

  test "the last milestone completing leaves no current milestone":
    var p = parseMilestoneFile("p", edgePlan)
    check p.applyMilestoneStatus("M2", "completed")
    check p.applyMilestoneStatus("M3", "completed")
    check p.currentMilestone == ""
    check p.summary.currentMilestoneTitle == ""

suite "initiatives: wire shapes":
  test "a progress read without a summary has one computed":
    let p = milestoneFileProgressFromJson(%*{"path": "m.org", "currentMilestone": "M2",
      "milestones": [{"id": "M1", "title": "One", "status": "completed"},
                     {"id": "M2", "title": "Two", "status": "planned"}]})
    check p.summary.totalMilestones == 2
    check p.summary.completedMilestones == 1
    check p.summary.progressPercent == 50
    check p.summary.currentMilestoneTitle == "Two"

  test "a list of initiatives may be a bare array":
    let listed = initiativesFromJson(%*[{"id": "a", "title": "A"}, {"id": "b"}])
    check listed.len == 2
    check listed[0].title == "A"
