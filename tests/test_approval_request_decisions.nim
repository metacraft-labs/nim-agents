## Deciding an agent's approval request from a front-end the operator
## trusts (`nim_agents/agent_harbor/approval_requests`; agent-harbor
## `specs/Interactive-Login-Requests.md` APR-AREQ12, `specs/CLI/approvals.md`).
##
## A front-end never signs a decision itself. Agent Harbor's key-custody
## broker serves only a pinned Agent Harbor executable (APR-AREQ14), so a
## host decides by running `ah approvals decide` and reading what it
## answers. This test covers the transport-free half that every such host
## shares: the operator's verdict as an action, the verdict read back from
## the action, the command's arguments, and the command's answer read as a
## decision or a refusal. Nothing is run here; the host's process runner is
## tested in the host, against the real `ah`.
##
## The decider a host supplies is an interface; its base refuses, so a
## source without one keeps today's behaviour (the request is decided in
## Agent Harbor's own UI).
##
## Falsifying mutations: drop the `--` guard on the request id (the
## "an id cannot become an option" case fails); pass a value as its own
## argument instead of `--option=value` (the "starts with '-'" case fails); let a reject go without a
## reason (the reason case fails); read the outcome from `status` instead of
## `decision.outcome` (the approved and rejected cases fail, since a decided
## request's status is `completed` either way).
## No mocks: pure functions over values and the JSON `ah` prints.
## Runs on the C and JS targets.

import std/[json, sequtils, strutils]
import unittest
import nim_agents/agent_harbor/[operator_actions, approval_requests]

suite "an approval request's verdict":
  test "approve and reject become a request-scoped decision on the request's route":
    let approve = decideApprovalRequest("s1", "apr-7", approve = true,
                                        itemId = "i1", server = "fleet")
    check approve.kind == oaDecideApproval
    check approve.scope == asRequest
    check approve.decision == "approve"
    check approve.itemId == "i1"
    check approve.server == "fleet"
    check routeOf(approve) == ("POST", "/api/v1/approval-requests/apr-7/decision")
    let reject = decideApprovalRequest("s1", "apr-7", approve = false,
                                       reason = "not this vendor")
    check reject.decision == "reject"
    check reject.text == "not this vendor"

  test "the verdict is read back from the action":
    let v = approvalRequestVerdictOf(decideApprovalRequest("s1", "apr-7",
      approve = false, reason = "too expensive", itemId = "i1", server = "fleet"))
    check v.requestId == "apr-7"
    check v.sessionId == "s1"
    check v.itemId == "i1"
    check v.server == "fleet"
    check not v.approve
    check v.reason == "too expensive"

  test "a rejection needs a reason, as Agent Harbor's decision route does":
    expect ValueError:
      discard approvalRequestVerdictOf(decideApprovalRequest("s1", "apr-7",
        approve = false))
    expect ValueError:
      discard approvalRequestVerdictOf(decideApprovalRequest("s1", "apr-7",
        approve = false, reason = "   "))

  test "only an approval request's approve or reject is a request verdict":
    expect ValueError:  # a sudo approval is the broker's, not a request
      discard approvalRequestVerdictOf(decideApproval("s1", "5", adApprove))
    expect ValueError:  # approve-for-session is a sudo or network verdict
      discard approvalRequestVerdictOf(
        decideApproval("s1", "5", adApproveForSession, scope = asRequest))
    var action = decideApprovalRequest("s1", "apr-7", approve = true)
    action.requestId = ""
    expect ValueError:
      discard approvalRequestVerdictOf(action)

suite "ah approvals decide's arguments":
  let approve = ApprovalRequestVerdict(requestId: "apr-7", approve: true)
  let reject = ApprovalRequestVerdict(requestId: "apr-7", approve: false,
                                      reason: "not this vendor")

  test "an approval names the request, the front-end and asks for JSON":
    check ahApprovalsDecideArgs(approve, "codetracer-xps") == @[
      "approvals", "decide", "--front-end=codetracer-xps", "--approve",
      "--json", "--", "apr-7"]

  test "a rejection carries its reason, and a server goes as --server":
    check ahApprovalsDecideArgs(reject, "codetracer-xps",
                                server = "http://127.0.0.1:8080") == @[
      "approvals", "decide", "--front-end=codetracer-xps", "--reject",
      "--reason=not this vendor", "--json",
      "--server=http://127.0.0.1:8080", "--", "apr-7"]

  test "a value that starts with '-' stays a value":
    # Each value is joined to its option (`--reason=...`), so a reason, a
    # server or a front-end name that starts with '-' is never read as a flag.
    let odd = ApprovalRequestVerdict(requestId: "apr-7", approve: false,
                                     reason: "--approve")
    let args = ahApprovalsDecideArgs(odd, "-x", server = "-y")
    check "--reason=--approve" in args
    check "--front-end=-x" in args
    check "--server=-y" in args
    check args.count("--approve") == 0

  test "an id cannot become an option":
    let hostile = ApprovalRequestVerdict(requestId: "--reject", approve: true)
    let args = ahApprovalsDecideArgs(hostile, "codetracer-xps")
    check args[^2] == "--"
    check args[^1] == "--reject"
    check args.count("--reject") == 1

  test "the arguments never carry a key":
    for a in ahApprovalsDecideArgs(reject, "codetracer-xps", server = "fleet"):
      check not a.startsWith("--api-key")
      check not a.startsWith("--bearer-token")

  test "a front-end name is Agent Harbor's: 1 to 64 of letters, digits, '-', '_', '.'":
    check isFrontEndName("codetracer-xps")
    check isFrontEndName("codetracer-host_1.lan")
    check isFrontEndName("a".repeat(64))
    check not isFrontEndName("")
    check not isFrontEndName("a".repeat(65))
    check not isFrontEndName("code tracer")
    check not isFrontEndName("codetracer/xps")
    expect ValueError:
      discard ahApprovalsDecideArgs(approve, "codetracer xps")
    expect ValueError:
      discard ahApprovalsDecideArgs(approve, "")

  test "a front-end name for a host":
    check frontEndNameFor("xps-nixos") == "codetracer-xps-nixos"
    check frontEndNameFor("Zahary's MacBook") == "codetracer-Zahary-s-MacBook"
    check isFrontEndName(frontEndNameFor("a".repeat(100)))

suite "what ah approvals decide answered":
  proc answered(outcome: string): string =
    $(%*{"id": "apr-7", "status": "completed", "category": "payment",
         "decision": {"outcome": outcome, "decidedBy": "op",
                      "decidedAt": "2026-12-13T10:00:00Z"}})

  test "an approval and a rejection, from the decision's outcome":
    let a = approvalOutcomeOfAh(0, answered("approved"), "")
    check a.kind == aoDecided
    check a.approved
    let r = approvalOutcomeOfAh(0, answered("rejected"), "")
    check r.kind == aoDecided
    check not r.approved

  test "a refusal is ah's own words, without its 'Error: ' prefix":
    let o = approvalOutcomeOfAh(1, "",
      "Error: not confirmed: polkit did not authenticate you\n")
    check o.kind == aoRefused
    check o.reason == "not confirmed: polkit did not authenticate you"

  test "a refusal keeps the last line ah wrote, the cause":
    let o = approvalOutcomeOfAh(1, "", "Error: deciding apr-7\n\nCaused by:\n" &
      "    403 Forbidden: the front-end codetracer-xps is revoked\n")
    check o.kind == aoRefused
    check o.reason == "403 Forbidden: the front-end codetracer-xps is revoked"

  test "exit 0 with an answer that names no outcome is not a decision":
    let o = approvalOutcomeOfAh(0, $(%*{"id": "apr-7", "status": "pending"}), "")
    check o.kind == aoRefused
    check "no decision" in o.reason
    check approvalOutcomeOfAh(0, "not json", "").kind == aoRefused

  test "a failure with nothing on stderr still says what failed":
    let o = approvalOutcomeOfAh(2, "", "")
    check o.kind == aoRefused
    check "exit 2" in o.reason

suite "whether this machine's front-end is enrolled":
  let listed = $(%*{"frontEnds": [
    {"name": "codetracer-xps", "enrolledBy": "op", "enrolledAt": "2026-12-13T10:00:00Z"},
    {"name": "codetracer-old", "enrolledBy": "op", "enrolledAt": "2026-12-01T10:00:00Z",
     "revokedAt": "2026-12-02T10:00:00Z"}]})

  test "the list's arguments, with no key":
    check ahFrontEndsListArgs() == @["approvals", "front-ends", "list", "--json"]
    check ahFrontEndsListArgs("http://h:1") ==
      @["approvals", "front-ends", "list", "--json", "--server=http://h:1"]

  test "an enrolled front-end is active; a revoked or unknown one is not":
    check frontEndIsActive(listed, "codetracer-xps")
    check not frontEndIsActive(listed, "codetracer-old")
    check not frontEndIsActive(listed, "codetracer-other")
    check not frontEndIsActive("not json", "codetracer-xps")
    check not frontEndIsActive($(%*{"frontEnds": "x"}), "codetracer-xps")

suite "the decider a host supplies":
  test "the base decider refuses, so a source without one decides nothing":
    var got: ApprovalRequestOutcome
    var calls = 0
    ApprovalRequestDecider().decide(ApprovalRequestVerdict(requestId: "apr-7",
      approve: true), proc(o: ApprovalRequestOutcome) =
        inc calls
        got = o)
    check calls == 1
    check got.kind == aoRefused
    check "Agent Harbor" in got.reason
    check not ApprovalRequestDecider().available
