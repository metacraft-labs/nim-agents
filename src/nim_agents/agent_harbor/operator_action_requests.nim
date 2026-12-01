## An operator's action (`operator_actions.OperatorAction`) as the request
## that carries it to an Agent Harbor server, over nim-agent-harbor's
## session actions.
##
## `operator_actions` is transport-free: a view builds an action and hands
## it to its data source. A source that talks to a server (a live source, or
## a desktop main process that carries requests for its windows) turns the
## action into a request here, sends it with its own transport, and reads
## the answer with nim-agent-harbor's `actionOutcomeOf`, which raises
## `HarborActionRefused` for every refusal, so a refused action is never
## shown as sent.
##
## The request goes to exactly the route `routeOf` names (its test checks
## each kind). The payload is what the route takes for what the operator
## chose:
##
## - an answer (`oaAnswerQuestion`, `oaRespondFeedback`, `oaSendDraft`): the
##   choices when there are any, a confirmation for `approve` / `reject`,
##   otherwise the text;
## - a permission (`oaDecidePermission`): the chosen option's id;
## - an instruction (`oaSendInstruction`, `oaInstructManager`): the prompt;
## - an approval (`oaDecideApproval`): `approve`, `approve_session` and
##   `deny` as the broker's allow, allow-for-the-session and deny, with the
##   operator's password as a sudo decision's credential.
##
## The other kinds raise `HarborError` naming the kind: those whose route is
## still only proposed (`routeOf` answers ("", "")), a launch (its task is
## built from the launch form, which is not done here yet) and a priority
## (a PATCH, which the transport does not carry yet).

import std/strutils
import nim_everywhere
import nim_agent_harbor/[client, session_actions, types]
import ./operator_actions

proc notSent(action: OperatorAction; why: string) =
  raise newException(HarborError, "the action " & $action.kind &
    " is not sent to Agent Harbor: " & why)

proc answerOf(action: OperatorAction): QuestionAnswer =
  ## The answer an answering action carries.
  if action.choices.len > 0:
    optionsAnswer(action.choices)
  elif action.decision in ["approve", "reject"]:
    confirmAnswer(action.decision == "approve")
  elif action.decision.len > 0:
    optionsAnswer(@[action.decision])
  else:
    textAnswer(action.text)

proc verdictOf(action: OperatorAction): ApprovalVerdict =
  case action.decision
  of $adApprove: avAllow
  of $adApproveForSession: avAllowForSession
  of $adDeny: avDeny
  else:
    notSent(action, "'" & action.decision & "' is not an approval decision")
    avDeny

proc operatorActionRequest*(client: HarborClient;
                            action: OperatorAction): HttpRequest =
  ## The request that carries `action` to the server `client` names. Raises
  ## `HarborError` for an action this client does not send, and for one
  ## that carries nothing to send (an empty answer or instruction).
  let s = action.sessionId
  case action.kind
  of oaAnswerQuestion, oaSendDraft:
    client.answerQuestionRequest(s, action.requestId, action.answerOf)
  of oaDecidePermission:
    client.answerQuestionRequest(s, action.requestId,
      optionsAnswer(@[action.decision]))
  of oaRespondFeedback:
    client.answerTaskFeedbackRequest(action.taskId, action.requestId,
      action.answerOf)
  of oaSendInstruction, oaInstructManager:
    client.promptSessionRequest(s, action.text)
  of oaStopSession:
    client.stopSessionRequest(s)
  of oaMarkViewing:
    client.markViewingRequest(s)
  of oaDecideApproval:
    if action.scope == asRequest:
      notSent(action, "an approval request is decided in Agent Harbor's own " &
        "UI, with the person credential (APR-AREQ6), which this client does " &
        "not hold")
    let kind = if action.scope == asNetwork: akDomain else: akSudo
    client.decideApprovalRequest(s, action.requestId, kind, action.verdictOf,
      credential = (if kind == akSudo: action.password.reveal else: ""))
  of oaLaunchTask:
    notSent(action, "a launch's task is not built from its form yet")
    HttpRequest()
  of oaSetPriority:
    notSent(action, "a priority is a PATCH, which the transport does not carry yet")
    HttpRequest()
  of oaCancelLogin, oaApproveSpecChange, oaRequestSpecChanges, oaRevertSpecChange,
     oaApplyStaged, oaDiscardStaged, oaStartInitiative, oaDecideSuggestion,
     oaStartTestRun, oaCancelTestRun, oaOpenTraceReplay, oaDownloadTrace:
    notSent(action, "Agent Harbor serves no route for it yet")
    HttpRequest()

proc keylessActionRequest*(action: OperatorAction): HttpRequest =
  ## The request that carries `action`, built for no server and with no
  ## credentials: its `url` is the path alone (`/api/v1/...`). For a desktop
  ## window, which never holds the key (D92): its host adds the server and
  ## the key and sends it. Raises `HarborError` as `operatorActionRequest`
  ## does. The window imports this module, never the Agent Harbor client.
  let keyless = newHarborClient("", proc(request: HttpRequest): HttpResponse =
    raise newException(HarborError, "a keyless request is sent by its host"))
  keyless.operatorActionRequest(action)
