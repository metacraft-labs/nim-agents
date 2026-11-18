## Opt-in semantic presentation over safe activity data. No renderer, signals,
## raw frames or host actions; a visible fact does not imply an action exists.
## Transport-free, like `activity` (see `agent_events`).
import std/strutils
import ./[agent_events, activity]

type
  ActivityFact* = object
    label*, value*, tone*: string
  ActivityPresentation* = object
    surface*, tone*, status*: string
    facts*: seq[ActivityFact]

proc stateTone(value: string): string =
  case value.toLowerAscii()
  of "completed", "complete", "success", "succeeded", "applied", "ready", "fence_complete": "success"
  of "failed", "error", "interrupted", "fence_failed", "fence_timeout": "error"
  of "started", "pending", "waiting", "awaiting_input", "in_progress", "running", "streaming", "paused": "attention"
  else: "neutral"

proc activityPresentation*(entry: ActivityEntry): ActivityPresentation =
  result.surface = if entry.role == arUser: "user"
    elif entry.role == arAssistant: "assistant"
    else:
      case entry.kind
      of aekToolCall, aekToolCallUpdate: "tool"
      of aekThoughtChunk: "thought"
      of aekPlan: "plan"
      of aekFileEdit, aekDiff: "change"
      of aekLlmRequest: "model"
      of aekError: "error"
      else: (if entry.data.sourceType.len > 0: entry.data.sourceType else: $entry.kind)
  # Connection state is used for admission and stream lifecycle. A provider's
  # reported status is a separate visible fact (running need not mean output).
  result.status = if entry.kind == aekConnection and entry.data.status.len > 0:
    entry.data.status else: entry.status
  result.tone = stateTone(result.status)
  if entry.kind == aekError: result.tone = "error"
  if entry.data.sourceType in ["agent_question", "login_required", "session_awaiting_input",
      "session_waiting_for_rate_limit_reset"]:
    result.tone = "attention"
  # An open silence incident needs the user's attention; the closing event
  # (new traffic arrived) is ordinary status.
  if entry.data.sourceType == "proxy_silence":
    for field in entry.data.presentationFields:
      if field.name == "state":
        result.tone = if field.value == "opened": "attention" else: "neutral"
  template fact(labelText, valueText: string; semanticTone = "neutral") =
    if valueText.len > 0:
      result.facts.add ActivityFact(label: labelText, value: valueText, tone: semanticTone)
  let event = entry.data
  case entry.kind
  of aekFileEdit:
    fact("File", event.filePath)
    fact("Changes", "+" & $event.linesAdded & " / −" & $event.linesRemoved & " lines", "success")
  of aekDiff: fact("File", event.filePath)
  of aekWorkspaceReady:
    fact("Workspace", event.workspacePath)
    fact("Working copy", event.workingCopyMode)
  of aekLlmRequest:
    fact("Model", event.model)
    if event.hasUsage:
      if event.inputTokens >= 0: fact("Input tokens", $event.inputTokens)
      if event.outputTokens >= 0: fact("Output tokens", $event.outputTokens)
      fact("Usage source", event.usageSource)
  of aekMilestoneProgress:
    if event.milestoneTotal > 0:
      fact("Progress", $event.milestoneCompleted & " / " & $event.milestoneTotal)
  else: discard
  for field in event.presentationFields:
    if entry.kind == aekPlan:
      fact(field.value.replace("_", " "), field.name, stateTone(field.value))
    else:
      let label = case field.name
        of "file_path", "path", "file": "File"
        of "start_line": "From line"
        of "end_line": "To line"
        of "request": "Request"
        of "category": "Category"
        of "summary": "If approved"
        of "kind": "Event"
        of "display_name": "Participant"
        of "transition": "Presence"
        of "totalCount": "Files in context"
        of "activeSubAgents": "Active agents"
        of "totalSubAgents": "Total agents"
        of "subAgentId": "Agent"
        of "parentSessionId": "Parent session"
        of "targetSessionId": "Target session"
        of "fenceId": "Synchronization"
        of "durationMs": "Duration (ms)"
        of "cumulativeWaitMs": "Wait (ms)"
        of "attempts": "Retry attempts"
        of "restartSeq": "Restart"
        of "stallType": "Recovered stall"
        of "triggerStatus": "Provider status"
        of "sourceExecutor": "Previous executor"
        of "targetExecutor": "Current executor"
        of "targetOs": "Operating system"
        of "flushedSeq": "Flushed sequence"
        of "limitWindow": "Limit window"
        of "resetAtMs": "Resets at (ms)"
        of "waitSeconds": "Wait (s)"
        of "from": "Previous priority"
        of "to": "Priority"
        of "part": "Traffic part"
        of "exchangeId": "Exchange"
        of "chunkIndex": "Chunk"
        of "chunkCount": "Chunks"
        of "capturedBytes": "Captured bytes"
        of "maxBytes": "Capture limit (bytes)"
        of "droppedExchangeId": "Dropped exchange"
        of "class": "Silence class"
        of "silentMs": "Silent (ms)"
        of "thresholdMs": "Threshold (ms)"
        of "name": "Observation"
        of "option": "Choice"
        of "stop_reason": "Stop reason"
        of "input_tokens": "Input tokens"
        of "output_tokens": "Output tokens"
        of "messageCount": "Messages"
        of "hasToolCalls": "Tool calls"
        of "exitCode", "exit_code": "Exit code"
        of "oldText": "Before"
        of "newText": "After"
        of "oldTextHead": "Before (start)"
        of "oldTextTail": "Before (end)"
        of "newTextHead": "After (start)"
        of "newTextTail": "After (end)"
        else: field.name.replace("_", " ").capitalizeAscii()
      fact(label, field.value, if field.name in ["kind", "outcome", "transition"]:
        stateTone(field.value) else: "neutral")

proc reportedActivityCondition*(timeline: ActivityTimeline): string =
  ## Provider reports describe the current turn, not transport completion or
  ## permission to send. Requests retain their meaning across the subsequent
  ## awaiting-input event only when it identifies the same request.
  var request = ""
  var first = timeline.entries.len
  while first > 0 and timeline.entries[first - 1].turn == timeline.turn:
    dec first
  for index in first ..< timeline.entries.len:
    let event = timeline.entries[index].data
    case timeline.entries[index].kind
    of aekCompleted, aekCancelled, aekError:
      result = ""
      request = ""
    of aekConnection:
      if event.state in {acsCompleted, acsCancelled, acsError, acsDisconnected}:
        result = ""
        request = ""
    of aekMessageChunk, aekThoughtChunk:
      result = ""
      request = ""
    else:
      case event.sourceType
      of "session_started", "session_resumed":
        result = ""
        request = ""
      of "agent_question", "login_required":
        result = if event.sourceType == "login_required": "Sign-in required"
          else: "Waiting for input"
        request = ""
        for field in event.presentationFields:
          if field.name == "request": request = field.value
      of "session_awaiting_input":
        var incoming = ""
        for field in event.presentationFields:
          if field.name == "request": incoming = field.value
        if result != "Sign-in required" or incoming.len == 0 or incoming != request:
          result = "Waiting for input"
        request = incoming
      of "session_ended":
        result = "Agent reported session end"
        request = ""
        for field in event.presentationFields:
          if field.name == "outcome":
            case field.value
            of "completed": result = "Agent reported completion"
            of "failed": result = "Agent reported failure"
            of "interrupted": result = "Agent reported interruption"
            else: discard
      else: discard
