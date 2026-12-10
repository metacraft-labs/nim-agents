## A session as it was at a moment of its history: the listing entry folded
## back from its event history, the way a front-end shows a session it seeks
## to (a read-only snapshot at a timeline moment).
##
## Agent Harbor's event history (`GET /api/v1/sessions/{id}/events/history`)
## lists events newest first; `sessionAt` takes them oldest first and keeps the
## first `count`. What it derives from them:
##
## - the status: the last `status` event kept (`queued` when there is none);
## - a pending question: when the last event kept is the agent asking (an
##   `agent_question`, a `session_awaiting_input`, or the server's log line
##   `agent question (<agent>): …`), the session waits for an answer;
## - the wait's kind: Agent Harbor sends `session_awaiting_input_kind`
##   (`kind`: `question_pending`, `turn_ended` or `unknown`) right after
##   each `session_awaiting_input`, with the same `request`. It is part of
##   the wait it follows (`session_event_types.sepRefinesWait`), as in the
##   activity timeline: it neither opens nor ends a wait, and it is not a
##   recent event. It settles whether the wait is a question:
##   `turn_ended` makes a question wait the end of the agent's turn
##   (`<session>:turn-ended:<n>`), which waits for the next instruction
##   until the operator's input, and `question_pending` makes such a wait a
##   question again;
## - the recent events: the last three kept, oldest first, as the listing
##   carries them (a wait's kind is none of them);
## - the update time: the last kept event's;
## - the plan progress: the last kept `plan` event's steps, done of all
##   (`planDone`, `planTotal`; none before the first plan).
##
## Everything else (prompt, agent, workspace) is the session's own.
##
## `sessionAt` is `foldEvent` repeated from the session's start, so a front-end
## that folds a live session's events one at a time (`fleet_fold`) and one
## that rebuilds the session at a moment read the same session.

import std/[json, strutils]
import ./[fleet_records, session_event_types]

export fleet_records

const
  ReplayRecentLimit* = 3
  QuestionWaitTag = ":native-question:"
    ## A question wait the step holds is `<session>:native-question:<n>`, as
    ## Agent Harbor names a question's request; `n` is the place of the
    ## event that named it.
  TurnEndedWaitTag = ":turn-ended:"
    ## A wait its kind settled as the end of the agent's turn:
    ## `<session>:turn-ended:<n>`, which `session_directory.inputWaitKind`
    ## reads as the idle prompt.

proc isQuestionEvent*(event: JsonNode): bool =
  let kind = event{"type"}.getStr
  kind in ["agent_question", "session_awaiting_input"] or
    (kind == "log" and event{"message"}.getStr.startsWith("agent question"))

proc questionIndexes*(eventsOldestFirst: openArray[JsonNode]): seq[int] =
  ## The positions where the agent asked something.
  for i, event in eventsOldestFirst:
    if event.isQuestionEvent: result.add i

proc eventTimeMs*(event: JsonNode; startMs: int64): int64 =
  ## When `event` happened: its timestamp is microseconds since the session
  ## started, and `startMs` places that start in time.
  startMs + event{"timestamp"}.getBiggestInt(0).int64 div 1000

proc turnEnded(session: FleetSession): bool =
  ## Whether the session waits on a turn's end this step named
  ## (`TurnEndedWaitTag`).
  session.awaitingInput and
    session.awaitingInputSource.startsWith(session.id & TurnEndedWaitTag)

proc holdsQuestion(session: FleetSession): bool =
  ## Whether the session waits on a question: a wait whose source names one,
  ## and never a turn's end this step named, whatever the session's id says.
  session.awaitingInput and not session.turnEnded and
    "question" in session.awaitingInputSource.toLowerAscii

proc settleWait(session: var FleetSession; kind: string; ordinal: int) =
  ## A live session's wait refined by its kind (`kind` of a
  ## `session_awaiting_input_kind`), as the activity timeline settles it
  ## (`activity_groups`, "Waits"): `turn_ended` makes a question wait the end
  ## of the agent's turn, and `question_pending` makes a turn's end this step
  ## named a question again, each named by the kind's place (`ordinal`). Any
  ## other kind, and a wait the listing named for another reason (a hook, the
  ## settle heuristic, a permission, a login), stay as they are. Without a
  ## wait there is nothing to refine: a kind opens none.
  case kind
  of "turn_ended":
    if session.holdsQuestion:
      session.awaitingInputSource = session.id & TurnEndedWaitTag & $ordinal
  of "question_pending":
    if session.turnEnded:
      session.awaitingInputSource = session.id & QuestionWaitTag & $ordinal
  else: discard

proc foldEvent*(session: var FleetSession; event: JsonNode; ordinal: int;
                startMs: int64; takeStatus = true) =
  ## One more event of the session's history folded into `session`: the step
  ## `sessionAt` repeats, and the one a fleet that follows a live session
  ## takes per event (`fleet_fold`). `ordinal` is the event's 1-based place in
  ## the history, which names a pending question's request. With
  ## `takeStatus = false` a `status` event is kept as activity but does not
  ## move the status, for a caller whose status comes from the lifecycle feed.
  ##
  ## The step owns only the waits it can see in the stream: a question, and
  ## the end of a turn that a wait's kind settles. After it, a live session
  ## waits on a question exactly when this event is the agent asking; any
  ## other event ends a question wait, except the wait's kind
  ## (`session_awaiting_input_kind`). That kind is part of the wait it
  ## follows: it is no recent event, opens and ends no wait, and settles
  ## whether the wait is a question (`settleWait`). A wait the listing
  ## reports for another reason (a hook such as the end of the agent's turn,
  ## the server's settle heuristic, a permission or a login) is the
  ## listing's, and a turn's end is no question either: an event neither
  ## ends nor renames them, except the operator's input reaching the session
  ## (`session_resumed`, `user_input`), which ends every wait. A session
  ## replayed from its start (`sessionAt`) only ever holds a question wait or
  ## a turn's end. The session has ended at its last update exactly when its
  ## status is no longer live.
  let at = event.eventTimeMs(startMs)
  let eventType = event{"type"}.getStr
  # A wait's kind refines the wait before it (`sepRefinesWait`).
  let refinement = refinesWait(eventType)
  session.updatedAtMs = max(session.updatedAtMs, at)
  if takeStatus and eventType == "status":
    session.rawStatus = event{"status"}.getStr
    session.status = parseFleetStatus(session.rawStatus)
  if eventType == "plan":
    # The latest plan replaces the progress whole (`planStepsOf`).
    let steps = planStepsOf(event)
    session.planDone = steps.done
    session.planTotal = steps.total
  if not refinement:
    var line = activityFromJson(event)
    line.timestampMs = at
    session.recent.add line
    if session.recent.len > ReplayRecentLimit:
      session.recent = session.recent[^ReplayRecentLimit .. ^1]
  if not session.status.isActive:
    session.endedAtMs = session.updatedAtMs
    session.awaitingInput = false
    session.awaitingInputSource = ""
  else:
    session.endedAtMs = 0
    let questionWait = not session.awaitingInput or session.holdsQuestion
    if refinement:
      session.settleWait(event.fieldStr("kind"), ordinal)
    elif eventType in ["session_resumed", "user_input"] or
        (questionWait and not event.isQuestionEvent):
      session.awaitingInput = false
      session.awaitingInputSource = ""
    elif questionWait:
      session.awaitingInput = true
      session.awaitingInputSource = session.id & QuestionWaitTag & $ordinal

proc sessionAt*(session: FleetSession; eventsOldestFirst: openArray[JsonNode];
                count: int; startMs: int64): FleetSession =
  ## `session` after its first `count` events. Event timestamps are
  ## microseconds since the session started; `startMs` places them in time.
  result = session
  let n = max(0, min(count, eventsOldestFirst.len))
  result.rawStatus = "queued"
  result.status = fsQueued
  result.awaitingInput = false
  result.awaitingInputSource = ""
  result.endedAtMs = 0
  result.recent = @[]
  result.planDone = 0
  result.planTotal = 0
  result.startedAtMs = startMs
  result.createdAtMs = startMs
  result.updatedAtMs = startMs
  for i in 0 ..< n:
    result.foldEvent(eventsOldestFirst[i], i + 1, startMs)

proc eventsOldestFirst*(history: JsonNode): seq[JsonNode] =
  ## The events of a history answer, oldest first.
  let events = history{"events"}
  if events.isNil or events.kind != JArray: return
  for i in countdown(events.len - 1, 0): result.add events[i]
