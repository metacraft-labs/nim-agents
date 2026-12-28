## An operator's action as the request that carries it to Agent Harbor
## (`nim_agents/agent_harbor/operator_action_requests`).
##
## Every action with a route is checked to go to exactly the route `routeOf`
## names, so the two cannot drift apart, and to carry the payload the route
## takes for what the operator chose. The actions this client does not send
## yet (a route still only proposed, a launch's task, a priority's PATCH)
## raise instead of sending something else.
##
## Pure: requests are built and read, nothing is sent. The payload shapes
## themselves are nim-agent-harbor's (`session_actions`), tested there and
## against a real server; this test checks the mapping from the action.
## Runs on the C and JS targets.

import std/[json, sequtils, strutils]
import unittest
import nim_everywhere
import nim_agent_harbor
import nim_agents/agent_harbor/[operator_actions, operator_action_requests]

const base = "https://harbor.test"
  ## https: the client sends a sudo password over plain http to a loopback
  ## address only.

proc client(): HarborClient =
  newHarborClient(base, proc(request: HttpRequest): HttpResponse =
    raise newException(HarborError, "no transport in this test"),
    HarborAuth(kind: akApiKey, token: "k"))

proc routed(request: HttpRequest): tuple[verb, path: string] =
  ## The request's verb and path, in `routeOf`'s form.
  check request.url.startsWith(base)
  ($request.httpMethod, request.url[base.len .. ^1])

proc bodyOf(request: HttpRequest): JsonNode = parseJson(request.body)

proc sent(action: OperatorAction): HttpRequest =
  let request = client().operatorActionRequest(action)
  # The one rule every sent action keeps: it goes where `routeOf` says.
  check request.routed == routeOf(action)
  request

suite "operator actions as requests":
  test "an answer to a question: text, choices or a confirmation":
    check sent(answerQuestion("s1", "q1", text = "use the cache")).bodyOf ==
      %*{"response": {"text": "use the cache"}}
    check sent(answerQuestion("s1", "q1", choices = @["a", "b"])).bodyOf ==
      %*{"response": {"optionIds": ["a", "b"]}}
    check sent(answerQuestion("s1", "q1", decision = "approve")).bodyOf ==
      %*{"response": {"confirm": true}}
    check sent(answerQuestion("s1", "q1", decision = "reject")).bodyOf ==
      %*{"response": {"confirm": false}}

  test "an answer to one of the session's feedback requests":
    check sent(answerQuestion("s1", "42", choices = @["a"])).bodyOf ==
      %*{"response": {"selectedOptions": ["a"]}}

  test "a permission gate is answered with the chosen option's id":
    check sent(decidePermission("s1", "q2", "allow_once")).bodyOf ==
      %*{"response": {"optionIds": ["allow_once"]}}

  test "a manager's draft is sent as it is":
    check sent(sendDraft("s1", "q3", text = "drafted")).bodyOf ==
      %*{"response": {"text": "drafted"}}
    check sent(sendDraft("s1", "q3", choices = @["b"])).bodyOf ==
      %*{"response": {"optionIds": ["b"]}}

  test "a task's feedback request is answered on the task's route":
    check sent(respondFeedback("t1", "7", text = "ok")).bodyOf ==
      %*{"response": {"text": "ok"}}
    check sent(respondFeedback("t1", "7", decision = "approve")).bodyOf ==
      %*{"response": {"confirmed": true}}

  test "an instruction to a session or a manager is a prompt":
    check sent(sendInstruction("s1", "next step")).bodyOf ==
      %*{"prompt": "next step"}
    check sent(instructManager("mgr", "plan it")).bodyOf ==
      %*{"prompt": "plan it"}

  test "stop":
    check sent(stopSession("s1")).bodyOf == newJObject()

  test "the viewing heartbeat":
    check sent(markViewing("s1")).body == ""

  test "sudo and network approvals, with the password only in a sudo one":
    check sent(decideApproval("s1", "5", adApprove)).bodyOf ==
      %*{"decision": {"action": "allow"}}
    check sent(decideApproval("s1", "5", adApproveForSession,
      password = "pw")).bodyOf ==
      %*{"decision": {"action": "allow-persist", "scope": "session"},
         "credential": "pw"}
    check sent(decideApproval("s1", "6", adDeny, scope = asNetwork)).bodyOf ==
      %*{"decision": {"action": "deny"}}

  test "the password never shows in the action's own text":
    let action = decideApproval("s1", "5", adApprove, password = "hunter2")
    check "hunter2" notin $action
    check "hunter2" in client().operatorActionRequest(action).body

  test "an empty answer or instruction is refused before it is sent":
    expect HarborError:
      discard client().operatorActionRequest(answerQuestion("s1", "q1"))
    expect HarborError:
      discard client().operatorActionRequest(sendInstruction("s1", " "))

  test "a decision that is not an approval decision is refused":
    var action = decideApproval("s1", "5", adApprove)
    action.decision = "maybe"
    expect HarborError:
      discard client().operatorActionRequest(action)

  test "an approval request is decided in Agent Harbor's own UI, never sent":
    try:
      discard client().operatorActionRequest(
        decideApproval("s1", "12", adApprove, scope = asRequest))
      fail()
    except HarborError as error:
      check "Agent Harbor" in error.msg
      check "person credential" in error.msg

  test "a keyless request names only the path, and carries no key":
    let action = stopSession("s1")
    let request = keylessActionRequest(action)
    check ($request.httpMethod, request.url) == ("POST", "/api/v1/sessions/s1/stop")
    check request.headers.allIt(it.name != "Authorization")
    expect HarborError:
      discard keylessActionRequest(launchTask("x", @[]))

  test "actions this client does not send raise, naming the action":
    for action in [cancelLogin("s1", "l1"),
                   setPriority("s1", "high"),
                   launchTask("do it", @[("repository", "r")]),
                   startInitiative("goal", @[]),
                   approveSpecChange("t1", "M1", "spec.md", "9"),
                   decideSuggestion("s1", "r1", "dismiss"),
                   startTestRun("s1", @["t"], @["os.linux"], "none", "never"),
                   downloadTrace("tr1")]:
      try:
        discard client().operatorActionRequest(action)
        fail()
      except HarborError as error:
        check ($action.kind) in error.msg
