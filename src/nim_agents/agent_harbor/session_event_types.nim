## Every Agent Harbor session event type, by its wire `type`: the group it
## belongs to, what answers it when it blocks the session, and whether the
## activity timeline gives it a line of its own or shows it as a generic row.
##
## The list is Agent Harbor's `SessionEvent` union, the `oneOf` in its
## published OpenAPI document (`public-repo/api/openapi.json` in the
## agent-harbor repository). `tests/test_session_event_types.nim` reads that
## document and fails when the two differ in either direction, so a type the
## server adds is named here, with a decision about how it is shown, before
## it reaches a session view.
##
## How each type is shown:
##
## - `sepOwnLine`: `activity_words.activityLine` has words for it, built
##   from its structured fields.
## - `sepGenericRow`: a deliberate choice, not an oversight. The timeline
##   shows one line naming the type (`activityLine`'s fallback: the wire type
##   with `_` as spaces), and the event's fields stay in its details.
## - `sepMetadata`: no line. It carries data that other lines or views
##   use, and one row per event would only be noise: link spans (the links
##   of a message), LLM traffic chunks (captured bodies, shown by a traffic
##   view), a usage record's timing, and a commit's patch id and message
##   digest (which refine the commit's own line).
## - `sepRefinesWait`: no line of its own. It refines the wait
##   (`session_awaiting_input`) it follows, with the same `request`, in
##   place (`activity_groups`, "Waits").
## - `sepRefinesEvent`: no line of its own. It refines the event it follows
##   in place, the way a wait's kind refines the wait: its fields join that
##   event's details (`activity_groups`, "Refinements"). Agent Harbor sends
##   two: `session_resumed_kind` after `session_resumed` (the same
##   `timestamp`) and `proxy_rate_limit_absorbed_reason` after
##   `proxy_rate_limit_absorbed` (the same `upstreamRequestId`).
##
## The groups sort the union by what an operator does with an event: follow
## the work, see the session's own life, answer it, watch its accounts and
## spend, or trace what it produced.
##
## Signal-free and app-agnostic; identical on the C and JS targets.

type
  SessionEventGroup* = enum
    segActivity = "activity"          ## what the agent does in a turn
    segLifecycle = "lifecycle"        ## the session's own life
    segBlockingWait = "blocking-wait" ## the session stops until answered
    segAccounts = "accounts"          ## accounts, rate limits, LLM traffic
    segSpend = "spend"                ## spend and budget limits
    segAttribution = "attribution"    ## commits, pull requests, inventory
    segFleet = "fleet"                ## fleet fences and hosts

  SessionEventAnswer* = enum
    ## What the operator sends to release a session that this event blocks.
    seaNone = "none"                     ## the event blocks nothing
    seaFeedbackRespond = "feedback-respond"
      ## `POST /sessions/:id/feedback/:request/respond`
    seaDeliver = "deliver"               ## Agent Harbor's `Session::deliver`
    seaPrompt = "prompt"                 ## `POST /sessions/:id/prompt`
    seaApproveBudget = "approve-budget"  ## `POST /sessions/:id/approve-budget`

  SessionEventPresentation* = enum
    sepOwnLine = "own-line"       ## `activityLine` has words for it
    sepGenericRow = "generic-row" ## shown by its type, deliberately
    sepRefinesWait = "refines-wait" ## refines the wait it follows
    sepRefinesEvent = "refines-event" ## refines the event it follows
    sepMetadata = "metadata"     ## carries data other lines use; no line

  SessionEventType* = object
    wire*: string ## the event's `type` on the wire
    group*: SessionEventGroup
    answer*: SessionEventAnswer
    presentation*: SessionEventPresentation

proc ev(wire: string; group: SessionEventGroup;
        presentation: SessionEventPresentation;
        answer = seaNone): SessionEventType =
  SessionEventType(wire: wire, group: group, answer: answer,
                   presentation: presentation)

const SessionEventTypes* = [
  # Activity
  ev("status", segActivity, sepOwnLine),
  ev("log", segActivity, sepOwnLine),
  ev("error", segActivity, sepOwnLine),
  ev("thought", segActivity, sepOwnLine),
  ev("tool_use", segActivity, sepOwnLine),
  ev("tool_result", segActivity, sepOwnLine),
  ev("file_edit", segActivity, sepOwnLine),
  ev("file_read", segActivity, sepOwnLine),
  ev("diff", segActivity, sepOwnLine),
  ev("user_input", segActivity, sepOwnLine),
  ev("plan", segActivity, sepOwnLine),
  ev("turn_complete", segActivity, sepOwnLine),
  ev("workspace", segActivity, sepOwnLine),
  ev("sub_agent", segActivity, sepOwnLine),
  ev("delegation", segActivity, sepOwnLine),
  ev("orchestration", segActivity, sepOwnLine),
  ev("llm_request", segActivity, sepOwnLine),
  ev("context_files", segActivity, sepOwnLine),
  ev("link_spans", segActivity, sepMetadata),
  # Lifecycle
  ev("session_started", segLifecycle, sepOwnLine),
  ev("session_awaiting_input", segLifecycle, sepOwnLine, seaPrompt),
  ev("session_awaiting_input_kind", segLifecycle, sepRefinesWait),
  ev("session_resumed", segLifecycle, sepOwnLine),
  ev("session_ended", segLifecycle, sepOwnLine),
  ev("session_leadership_migrated", segLifecycle, sepOwnLine),
  ev("participant", segLifecycle, sepOwnLine),
  ev("context_injection", segLifecycle, sepOwnLine),
  ev("session_activity_observation", segLifecycle, sepOwnLine),
  ev("priority_changed", segLifecycle, sepOwnLine),
  # agent-harbor 91f9e53a. `ah agent status` prints a line for a command
  # handed to a person, its return and a supervision record, and none for a
  # runner's report (status.rs:781, "never stored"); a resume's kind refines
  # the resume it follows.
  ev("session_resumed_kind", segLifecycle, sepRefinesEvent),
  ev("command_handed_to_person", segLifecycle, sepOwnLine),
  ev("command_returned", segLifecycle, sepOwnLine),
  ev("session_supervision", segLifecycle, sepOwnLine),
  ev("runner_report", segLifecycle, sepMetadata),
  # Blocking waits
  ev("agent_question", segBlockingWait, sepOwnLine, seaFeedbackRespond),
  ev("login_required", segBlockingWait, sepOwnLine, seaDeliver),
  ev("approval_required", segBlockingWait, sepOwnLine, seaDeliver),
  # Accounts, rate limits and LLM traffic
  ev("proxy_credential_rotated", segAccounts, sepOwnLine),
  ev("proxy_rate_limit_absorbed", segAccounts, sepOwnLine),
  ev("dispatcher_restarted", segAccounts, sepOwnLine),
  ev("anti_halting_resume_confirmed", segAccounts, sepOwnLine),
  ev("session_waiting_for_rate_limit_reset", segAccounts, sepOwnLine),
  ev("session_rate_limit_wait_completed", segAccounts, sepOwnLine),
  ev("session_account_switched", segAccounts, sepOwnLine),
  ev("llm_traffic", segAccounts, sepMetadata),
  ev("llm_traffic_cap_reached", segAccounts, sepOwnLine),
  ev("proxy_silence", segAccounts, sepOwnLine),
  ev("investigation_verdict", segAccounts, sepOwnLine),
  ev("agent_cache_report", segAccounts, sepOwnLine),
  ev("llm_usage", segAccounts, sepOwnLine),
  ev("agent_session_report", segAccounts, sepOwnLine),
  ev("llm_usage_timing", segAccounts, sepMetadata),
  ev("prevented_halts", segAccounts, sepOwnLine),
  # agent-harbor 91f9e53a. `ah agent status` prints a line for a provider
  # overload hold and an overload resume, and none for the session's account
  # handoff (status.rs:800, "not a timeline entry this listing prints"); an
  # absorbed rate limit's reason refines the absorbed rate limit.
  ev("proxy_rate_limit_absorbed_reason", segAccounts, sepRefinesEvent),
  ev("proxy_overload_hold", segAccounts, sepOwnLine),
  ev("overload_resume", segAccounts, sepOwnLine),
  ev("session_account_handoff", segAccounts, sepMetadata),
  # Spend
  ev("spend_warning", segSpend, sepOwnLine),
  ev("budget_circuit_breaker_tripped", segSpend, sepOwnLine, seaApproveBudget),
  ev("budget_override_approved", segSpend, sepOwnLine),
  # agent-harbor 91f9e53a: a budget hold cleared (status.rs:518).
  ev("budget_constraint_expired", segSpend, sepOwnLine),
  # Attribution
  ev("session_git_commit_attributed", segAttribution, sepOwnLine),
  ev("session_pull_request_attributed", segAttribution, sepOwnLine),
  ev("session_repo_inventory_sample", segAttribution, sepOwnLine),
  ev("session_deep_research_completed", segAttribution, sepOwnLine),
  ev("session_git_commit_patch_id", segAttribution, sepMetadata),
  ev("session_git_commit_message_digest", segAttribution, sepMetadata),
  ev("session_pull_request_merge_observed", segAttribution, sepOwnLine),
  ev("session_pull_request_base_branch", segAttribution, sepOwnLine),
  # Fleet
  ev("fleet_fence", segFleet, sepOwnLine),
  ev("fleet_host", segFleet, sepOwnLine),
]

proc sessionEventType*(wire: string; found: var SessionEventType): bool =
  ## Whether `wire` names a known session event type; `found` is its entry.
  for entry in SessionEventTypes:
    if entry.wire == wire:
      found = entry
      return true
  false

proc showsNoLine*(wire: string): bool =
  ## Whether an event of type `wire` is metadata, folded into no line.
  var entry: SessionEventType
  sessionEventType(wire, entry) and entry.presentation == sepMetadata

proc isSessionEventType*(wire: string): bool =
  var entry: SessionEventType
  sessionEventType(wire, entry)
