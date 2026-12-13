## Deciding an agent's approval request from a front-end the operator
## trusts.
##
## Agent Harbor lets an enrolled front-end decide approval requests itself
## (agent-harbor `specs/Interactive-Login-Requests.md` APR-AREQ12): a
## decision key in the platform's key store signs a single-use challenge the
## server binds to the request and the decision, after the operating system
## has confirmed the person. The key is reachable only from a pinned Agent
## Harbor executable (on Linux, `ah-key-custody`'s broker refuses every other
## program, APR-AREQ14), so a front-end never signs anything itself: it runs
## `ah approvals decide` (`specs/CLI/approvals.md`), which reads the
## challenge, checks the bytes it is asked to sign, has the platform sign
## them and sends the decision.
##
## This module is the transport-free half every such front-end shares:
##
## - `approvalRequestVerdictOf` reads the operator's verdict from the action
##   a view built (`operator_actions.decideApprovalRequest`);
## - `ahApprovalsDecideArgs` is the command's arguments, which never carry a
##   key (the host passes the API key in the child's environment as
##   `AH_API_KEY`, which `ah` reads);
## - `approvalOutcomeOfAh` reads what the command answered;
## - `ApprovalRequestDecider` is what a host supplies to a data source. The
##   base refuses, so a source without a decider keeps handing the request
##   off to Agent Harbor's own UI.
##
## Running the command is the host's (it owns processes and the terminal the
## operating system's confirmation may need).

import std/[json, strutils]
import nim_everywhere/platform
import ./operator_actions

type
  ApprovalRequestVerdict* = object
    ## The operator's verdict on one approval request.
    server*: string      ## the fleet server the item comes from; "" for local
    sessionId*: string
    itemId*: string      ## the inbox item, when the verdict answers one
    requestId*: string   ## the approval request's id
    approve*: bool
    reason*: string      ## why; required to reject

  ApprovalOutcomeKind* = enum
    aoDecided   ## the server recorded the decision
    aoRefused   ## nothing was decided; `reason` says why

  ApprovalRequestOutcome* = object
    case kind*: ApprovalOutcomeKind
    of aoDecided:
      approved*: bool
    of aoRefused:
      reason*: string    ## Agent Harbor's own words where it gave some

  ApprovalOutcomeCallback* = proc(outcome: ApprovalRequestOutcome) {.closure.}

  ApprovalRequestDecider* = ref object of RootObj
    ## Decides approval requests for a data source. A host that can run
    ## `ah approvals decide` as an enrolled front-end supplies its own.

const
  FrontEndNamePrefix* = "codetracer-"
    ## How CodeTracer names itself as a front-end, before the host's name.
  NotDecidedHere* = "this front-end does not decide approval requests; " &
    "decide it in Agent Harbor"

proc refused*(reason: string): ApprovalRequestOutcome =
  ApprovalRequestOutcome(kind: aoRefused, reason: reason)

proc decided*(approved: bool): ApprovalRequestOutcome =
  ApprovalRequestOutcome(kind: aoDecided, approved: approved)

method available*(decider: ApprovalRequestDecider): bool {.base.} =
  ## Whether the decider can decide here now (enrolled, with a key store).
  ## A view offers Approve and Reject only when it can.
  false

method decide*(decider: ApprovalRequestDecider; verdict: ApprovalRequestVerdict;
               done: ApprovalOutcomeCallback) {.base.} =
  ## Decides `verdict` and calls `done` once. The base decides nothing.
  done(refused(NotDecidedHere))

proc approvalRequestVerdictOf*(action: OperatorAction): ApprovalRequestVerdict =
  ## The verdict an approval request's decision carries. Raises `ValueError`
  ## for anything else (a sudo or network approval, approve-for-session or
  ## deny), for an action with no request id, and for a rejection without a
  ## reason, which Agent Harbor's decision route requires.
  if action.kind != oaDecideApproval or action.scope != asRequest:
    raise newException(ValueError, "not an approval request's decision")
  if action.requestId.len == 0:
    raise newException(ValueError, "an approval request's decision names no request")
  let approve =
    if action.decision == $adApprove: true
    elif action.decision == $adReject: false
    else:
      raise newException(ValueError, "'" & action.decision &
        "' is not an approval request's verdict (approve or reject)")
  let reason = action.text.strip
  if not approve and reason.len == 0:
    raise newException(ValueError, "a rejection needs a reason")
  ApprovalRequestVerdict(server: action.server, sessionId: action.sessionId,
    itemId: action.itemId, requestId: action.requestId, approve: approve,
    reason: reason)

proc isFrontEndName*(name: string): bool =
  ## Agent Harbor's rule for a front-end's name: 1 to 64 ASCII letters,
  ## digits, `-`, `_` or `.` (APR-AREQ12, the enrolment wire).
  if name.len notin 1..64: return false
  for c in name:
    if c notin {'A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.'}: return false
  true

proc frontEndNameFor*(hostName: string): string =
  ## CodeTracer's front-end name on host `hostName`: `codetracer-<host>`,
  ## with each character Agent Harbor does not allow made `-`, cut to 64.
  result = FrontEndNamePrefix
  for c in hostName:
    result.add(if c in {'A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.'}: c else: '-')
  if result.len > 64: result.setLen(64)

proc ahApprovalsDecideArgs*(verdict: ApprovalRequestVerdict; frontEnd: string;
                            server = ""): seq[string] =
  ## The arguments of `ah approvals decide` for `verdict`, as front-end
  ## `frontEnd`, against `server` (a URL or a catalog name; "" for this
  ## machine's daemon). Each value is joined to its option (`--reason=…`),
  ## so a value that starts with `-` stays a value, and the request id comes
  ## after `--`. No key: `ah` reads `AH_API_KEY` from its environment.
  ## Raises `ValueError` for a front-end name Agent Harbor would refuse.
  if not frontEnd.isFrontEndName:
    raise newException(ValueError, "'" & frontEnd & "' is not a front-end name")
  result = @["approvals", "decide", "--front-end=" & frontEnd]
  if verdict.approve:
    result.add "--approve"
  else:
    result.add "--reject"
    result.add "--reason=" & verdict.reason
  result.add "--json"
  if server.len > 0:
    result.add "--server=" & server
  result.add "--"
  result.add verdict.requestId

proc ahFrontEndsListArgs*(server = ""): seq[string] =
  ## The arguments of `ah approvals front-ends list --json` against `server`
  ## ("" for this machine's daemon). No key, as for `ahApprovalsDecideArgs`.
  result = @["approvals", "front-ends", "list", "--json"]
  if server.len > 0: result.add "--server=" & server

proc frontEndIsActive*(listJson, name: string): bool =
  ## Whether `ah approvals front-ends list --json`'s answer (`frontEnds`,
  ## revoked ones included) holds front-end `name` and it is not revoked.
  ## False for anything that does not parse.
  try:
    let list = parseJsonText(listJson){"frontEnds"}
    if list == nil or list.kind != JArray: return false
    for f in list:
      if f{"name"} != nil and f{"name"}.getStr == name:
        let revoked = f{"revokedAt"}
        return revoked == nil or revoked.kind == JNull
  except JsonParsingError:
    discard
  false

proc lastLine(text: string): string =
  for line in text.splitLines:
    let l = line.strip
    if l.len > 0: result = l

proc approvalOutcomeOfAh*(exitCode: int; stdout, stderr: string): ApprovalRequestOutcome =
  ## What `ah approvals decide --json` answered. A decision is exit 0 with
  ## the request's JSON whose `decision.outcome` is `approved` or `rejected`
  ## (its `status` is `completed` either way). Anything else is a refusal
  ## carrying `ah`'s last line on stderr, its cause, without the `Error: `
  ## prefix.
  if exitCode == 0:
    try:
      # `parseJsonText`: a malformed answer raises `JsonParsingError` on the
      # JS backend too, where `parseJson` throws a foreign `SyntaxError`.
      let outcome = parseJsonText(stdout){"decision", "outcome"}
      if outcome != nil and outcome.kind == JString:
        case outcome.getStr
        of "approved": return decided(true)
        of "rejected": return decided(false)
        else: discard
    except JsonParsingError:
      discard
    return refused("ah approvals decide answered no decision")
  var why = stderr.lastLine
  if why.startsWith("Error: "): why = why["Error: ".len .. ^1].strip
  if why.len == 0: why = "ah approvals decide failed (exit " & $exitCode & ")"
  refused(why)
