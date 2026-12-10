## The inbox cursor of nim-agents: the approved cursor rules (Next to the top
## excluding the item on screen; Prev back along the items visited that still
## wait, wrapping to the last item; an item that leaves is on no cursor), the
## targets of the next presses they give (`aheadOf`), the cursor's wire shapes
## (a read with `?cursor=`, a move's answer, the inbox stream's frames), and
## `FastCursor`, the front-end's half of fast Next and Prev: a press switches
## at once from what it holds and the server's bookkeeping follows.
##
## Every input is JSON written out here, in the shape of the REST contract's
## text and its published OpenAPI document.

import std/[json, unittest]
import nim_agents/agent_harbor/[inbox, inbox_cursor]

proc r(id: string): InboxItemRef = InboxItemRef(id: id)

proc refs(ids: varargs[string]): seq[InboxItemRef] =
  for id in ids: result.add r(id)

proc snapshotOf(ids: varargs[string]): InboxSnapshot =
  for i, id in ids:
    result.items.add InboxItem(id: id, position: i + 1,
                               session: InboxSession(id: "s-" & id))

proc ahead(next, prev: seq[InboxItemRef]; basedOn: int64): CursorAhead =
  CursorAhead(next: next, prev: prev, basedOn: basedOn, known: true)

suite "the approved cursor rules":
  test "Next goes to the top, excluding the item on screen, and pushes the item left":
    var c: InboxCursor
    let order = refs("a", "b", "c")
    check walkNext(order, c) == (true, r("a"))
    check walkNext(order, c) == (true, r("b"))
    check walkNext(order, c) == (true, r("a"))
    check c.visited == refs("a", "b")

  test "Prev returns along the visited stack":
    var c: InboxCursor
    let order = refs("a", "b", "c")
    discard walkNext(order, c)                   # a
    discard walkNext(refs("c", "a", "b"), c)     # c
    check walkPrev(order, c) == (true, r("a"))
    check c.visited.len == 0

  test "Prev skips and discards visited items that left the inbox":
    var c: InboxCursor
    discard walkNext(refs("a", "b", "c"), c)     # a
    discard walkNext(refs("b", "a", "c"), c)     # b
    discard walkNext(refs("c", "a", "b"), c)     # c; visited a, b
    # `b` was answered meanwhile: Prev skips it and lands on `a`.
    check walkPrev(refs("c", "a"), c) == (true, r("a"))
    check c.visited.len == 0

  test "Prev at the first item, with nothing left on the stack, wraps to the last":
    var c: InboxCursor
    discard walkNext(refs("a", "b", "c"), c)     # a, nothing visited before
    check walkPrev(refs("a", "b", "c"), c) == (true, r("c"))
    # On the last item with nothing visited, Prev stays.
    check walkPrev(refs("a", "b", "c"), c) == (false, r("c"))

  test "an item that leaves the inbox is on no cursor; Next starts from the top":
    var c: InboxCursor
    discard walkNext(refs("a", "b"), c)          # a
    discard walkNext(refs("a", "b"), c)          # b; visited a
    check walkNext(refs("a", "c"), c) == (true, r("a"))   # b left
    # The item that left was not pushed: only `a` is behind.
    check c.visited == refs("a")

  test "with no item at all nothing moves and the cursor is on nothing":
    var c = InboxCursor(current: r("a"), visited: refs("b"))
    check walkNext(newSeq[InboxItemRef](), c) == (false, InboxItemRef())
    check walkPrev(newSeq[InboxItemRef](), c) == (false, InboxItemRef())
    check c.current.isNone

suite "the targets of the next presses":
  test "a fresh cursor over three items":
    let a = aheadOf(refs("a", "b", "c"), InboxCursor())
    check a.next == refs("a", "b", "a")
    check a.prev == refs("c")

  test "mid-walk: Next continues from the item on screen, Prev runs down the stack and wraps":
    var c: InboxCursor
    discard walkNext(refs("a", "b", "c"), c)     # a
    discard walkNext(refs("a", "b", "c"), c)     # b; visited a
    let a = aheadOf(refs("a", "b", "c"), c, depth = 3)
    check a.next == refs("a", "b", "a")
    check a.prev == refs("a", "c")                 # pop a, then wrap to c, then stay
    # Computing the targets moves nothing.
    check c.current == r("b")
    check c.visited == refs("a")

  test "one item: Next has nowhere to go, Prev wraps onto it once":
    let a = aheadOf(refs("a"), InboxCursor())
    check a.next == refs("a")
    check a.prev == refs("a")
    let onIt = aheadOf(refs("a"), InboxCursor(current: r("a")))
    check onIt.next.len == 0
    check onIt.prev.len == 0

  test "nothing waiting: nothing ahead":
    let a = aheadOf(newSeq[InboxItemRef](), InboxCursor())
    check a.next.len == 0
    check a.prev.len == 0

suite "the cursor's wire shapes":
  test "a read with ?cursor= keeps the items in order and carries the cursor's position, ahead inside it":
    let read = inboxReadFromJson(parseJson("""{
      "items": [{"id": "a@1", "kind": "ended_turn", "session": {"id": "a"}},
                {"id": "b@1", "kind": "blocked_question", "session": {"id": "b"}}],
      "generatedAt": "2026-11-29T08:00:00Z",
      "cursor": {"name": "default", "itemId": "b@1", "visitedDepth": 2, "cursorVersion": 7,
                 "ahead": {"next": ["a@1"], "prev": ["a@1", "b@1"], "basedOn": 7}}}"""))
    check read.snapshot.orderOf == refs("a@1", "b@1")
    check read.cursor.known
    check read.cursor.name == "default"
    check read.cursor.item == r("b@1")
    check read.cursor.visitedDepth == 2
    check read.cursor.cursorVersion == 7
    check read.ahead.known
    check read.ahead.next == refs("a@1")
    check read.ahead.prev == refs("a@1", "b@1")
    check read.ahead.basedOn == 7

  test "an ahead at the top level of a read is not the cursor's (negative control)":
    let read = inboxReadFromJson(parseJson("""{"items": [],
      "cursor": {"name": "default", "itemId": null, "visitedDepth": 0, "cursorVersion": 0},
      "ahead": {"next": ["a@1"], "prev": [], "basedOn": 0}}"""))
    check read.cursor.known
    check not read.ahead.known

  test "a read without a cursor knows none, and a null itemId is on nothing":
    let plain = inboxReadFromJson(parseJson("""{"items": []}"""))
    check not plain.cursor.known
    check not plain.ahead.known
    let fresh = inboxReadFromJson(parseJson(
      """{"items": [], "cursor": {"name": "default", "itemId": null, "cursorVersion": 0}}"""))
    check fresh.cursor.known
    check fresh.cursor.item.isNone

  test "a move's answer: the item landed on, the version, the stack's depth and ahead":
    let answer = cursorAnswerFromJson(parseJson("""{
      "item": {"id": "a@1", "kind": "ended_turn", "session": {"id": "a", "label": "A"}},
      "visitedDepth": 1, "cursorVersion": 4,
      "ahead": {"next": ["b@1"], "prev": [], "basedOn": 4}}"""))
    check answer.hasItem
    check answer.item.id == "a@1"
    check answer.item.session.label == "A"
    check answer.cursorVersion == 4
    check answer.visitedDepth == 1
    check answer.ahead.next == refs("b@1")
    check answer.ahead.prev.len == 0
    let none = cursorAnswerFromJson(parseJson("""{"item": null, "cursorVersion": 4}"""))
    check not none.hasItem

  test "the stream's resync and changed frames":
    let resync = inboxNoticeOf("resync", """{"epoch":"e1","seq":1,"reason":"reconnected","nextChangeAt":"2026-11-24T21:03:40Z"}""", "e1:1")
    check resync.kind == inResync
    check resync.reason == "reconnected"
    check resync.epoch == "e1"
    check resync.sequence == 1
    check resync.id == "e1:1"
    check resync.nextChangeAtMs > 0
    let changed = inboxNoticeOf("changed", """{"epoch":"e1","seq":2,"entered":["c@1"],"left":["a@1"],"claims":["b@1"],"reasons":["entered","left","claim"]}""", "e1:2")
    check changed.kind == inChanged
    check changed.entered == refs("c@1")
    check changed.left == refs("a@1")
    check changed.claims == refs("b@1")
    check changed.reasons == @["entered", "left", "claim"]
    check changed.cursors.len == 0

  test "a cursor move told on the stream: each cursors entry is the whole position, ahead included":
    let moved = inboxNoticeOf("changed", """{"epoch":"e1","seq":3,"reasons":["cursor"],
      "cursors":[{"name":"default","itemId":"b@1","visitedDepth":1,"cursorVersion":5,
                  "ahead":{"next":["a@1"],"prev":["c@1"],"basedOn":5}},
                 {"name":"ci-7","itemId":null,"visitedDepth":0,"cursorVersion":2}]}""", "e1:3")
    check moved.cursors.len == 2
    let (found, notice) = moved.cursorNoticeFor("default")
    check found
    check notice.item == r("b@1")
    check notice.cursorVersion == 5
    check notice.ahead.known
    check notice.ahead.next == refs("a@1")
    let (foundOther, other) = moved.cursorNoticeFor("ci-7")
    check foundOther
    check other.item.isNone
    check not other.ahead.known
    check not moved.cursorNoticeFor("missing")[0]

  test "a frame of another kind, or data that is not JSON, is kept as other and never raises":
    check inboxNoticeOf("keep-alive", "", "").kind == inOther
    check inboxNoticeOf("changed", "not json", "e1:9").kind == inOther
    check inboxNoticeOf("changed", "[1]", "e1:9").kind == inOther

suite "FastCursor: a press never waits on the server":
  setup:
    let three = snapshotOf("a", "b", "c")
    var fc = newFastCursor()
    discard fc.reconcileRead(CursorState(known: true, name: "default", cursorVersion: 0),
                     ahead(refs("a", "b", "a"), refs("c"), 0))

  test "with three items waiting, Next walks them in the server's order, at once":
    let p1 = fc.press(three, pdNext)
    check p1.switched
    check not p1.pending
    check p1.target == r("a")
    check fc.onScreen == r("a")
    check p1.post.direction == pdNext
    check p1.post.expectedVersion == 0
    check p1.post.landedOn == "a"
    let p2 = fc.press(three, pdNext)
    check p2.target == r("b")
    # Press k of a burst sends basedOn + k - 1: the version the first press
    # leaves, so the second is current when it arrives and lands on `b`.
    check p2.post.expectedVersion == 1
    check fc.press(three, pdNext).post.expectedVersion == 2
    check fc.inFlight == 3

  test "Prev returns along the items visited, from what the cursor holds":
    discard fc.press(three, pdNext)      # a
    discard fc.press(three, pdNext)      # b
    let back = fc.press(three, pdPrev)
    check back.switched
    check back.target == r("a")
    # After Prev, Next holds no target until the server answers: which items
    # the lap has visited is the server's, so a Next now waits.
    let after = fc.press(three, pdNext)
    check after.pending
    check not after.switched
    check fc.onScreen == r("a")

  test "once every post is answered, the next press sends the server's version":
    discard fc.press(three, pdNext)       # a, sent at 0
    discard fc.press(three, pdNext)       # b, sent at 1
    discard fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "a"),
      cursorVersion: 1, ahead: ahead(refs("b", "c"), refs("c"), 1)))
    discard fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "b"),
      cursorVersion: 2, ahead: ahead(refs("c", "a"), refs("a", "c"), 2)))
    check fc.inFlight == 0
    let p = fc.press(three, pdNext)
    check p.target == r("c")
    check p.post.expectedVersion == 2

  test "a front-end that holds no version sends none":
    var lone = newFastCursor()
    check lone.press(three, pdNext).post.expectedVersion == -1
    check lone.press(three, pdNext).post.expectedVersion == -1

  test "Prev at the first item wraps to the last":
    let wrapped = fc.press(three, pdPrev)
    check wrapped.switched
    check wrapped.target == r("c")

  test "a press past what ahead holds is pending, and the answer puts its item on screen":
    let order = snapshotOf("a", "b", "c", "d")
    discard fc.reconcileRead(CursorState(known: true, name: "default", cursorVersion: 0),
                     ahead(refs("a", "b", "a"), refs("d"), 0))
    discard fc.press(order, pdPrev)       # d
    let p = fc.press(order, pdPrev)       # the prev targets are used up
    check not p.switched
    check p.pending
    check fc.pending
    check fc.onScreen == r("d")
    check p.post.landedOn == ""
    # The first post's answer: the server agrees on `d`.
    check fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "d"),
      cursorVersion: 1, ahead: ahead(refs("a"), refs("d"), 1))).moveTo.isNone
    # The waiting post's answer: the server stayed on `d`; nothing pends.
    let settled = fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "d"),
      cursorVersion: 2, ahead: ahead(refs("a"), refs("d"), 2)))
    check not fc.pending
    check settled.moveTo.isNone           # already on screen
    check fc.inFlight == 0

  test "a pending press whose answer lands elsewhere moves the screen there":
    var lone = newFastCursor()
    let p = lone.press(three, pdNext)     # no ahead at all yet
    check p.pending
    let landed = lone.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "a"),
      cursorVersion: 1, ahead: ahead(refs("b"), refs("c"), 1)))
    check landed.moveTo == r("a")
    check lone.onScreen == r("a")
    check lone.press(three, pdNext).target == r("b")

  test "an ahead target that left the inbox makes the press wait rather than guess":
    let shrunk = snapshotOf("b", "c")     # `a` was answered elsewhere
    let p = fc.press(shrunk, pdNext)
    check p.pending
    check not p.switched

  test "a server that disagrees never moves the item on screen; the next press follows the server":
    discard fc.press(three, pdNext)       # a
    let r1 = fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "b"),
      cursorVersion: 1, ahead: ahead(refs("c"), refs("b"), 1)))
    check r1.moveTo.isNone
    check fc.onScreen == r("a")
    check fc.press(three, pdNext).target == r("c")

  test "answers to earlier presses do not overwrite the targets of later ones":
    discard fc.press(three, pdNext)       # a
    discard fc.press(three, pdNext)       # b
    # The answer to the first press: its ahead is from `a`, not from `b`.
    discard fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "a"),
      cursorVersion: 1, ahead: ahead(refs("b", "a", "b"), refs("c"), 1)))
    check fc.press(three, pdNext).target == r("a")   # from `b`, by the order held

  test "a move made on another device moves the screen when the operator has not pressed since":
    let other = fc.reconcileNotice(CursorNotice(name: "default", item: r("b"),
      cursorVersion: 1, ahead: ahead(refs("a"), refs("c"), 1)), three)
    check other.moveTo == r("b")
    check fc.onScreen == r("b")
    check fc.press(three, pdNext).target == r("a")

  test "a move told on the stream while this front-end's own presses are in flight leaves the screen alone":
    discard fc.press(three, pdNext)       # a, posted, unanswered
    # Another device's newer move to another item: the operator's own press
    # wins, and its answer, not the frame, settles the cursor.
    let elsewhere = fc.reconcileNotice(CursorNotice(name: "default", item: r("c"),
      cursorVersion: 5, ahead: ahead(refs("a"), refs("b"), 5)), three)
    check elsewhere.moveTo.isNone
    check fc.onScreen == r("a")
    check fc.heldAhead.next == refs("b", "a")
    let told = fc.reconcileNotice(CursorNotice(name: "default", item: r("a"),
      cursorVersion: 1, ahead: ahead(refs("b"), refs("c"), 1)), three)
    check told.moveTo.isNone
    check fc.onScreen == r("a")
    # The same move's answer arrives after its frame: nothing moves either.
    check fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "a"),
      cursorVersion: 1, ahead: ahead(refs("b"), refs("c"), 1))).moveTo.isNone
    # A stale frame (an older version) changes nothing.
    check fc.reconcileNotice(CursorNotice(name: "default", item: r("c"),
      cursorVersion: 0), three).moveTo.isNone
    check fc.onScreen == r("a")

  test "a remote move to an item this front-end does not hold is not followed":
    check fc.reconcileNotice(CursorNotice(name: "default", item: r("z"),
      cursorVersion: 1), three).moveTo.isNone

  test "right after the inbox changed, a press waits rather than switch to a target of the order before":
    # An item arrives on top: by the targets held Next would go to `a`, but
    # the server's Next goes to the new top.
    let four = snapshotOf("n", "a", "b", "c")
    fc.forgetAhead()
    check not fc.heldAhead.known
    let p = fc.press(four, pdNext)
    check p.posts
    check p.pending
    check not p.switched
    check fc.onScreen.isNone
    let landed = fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "n"),
      cursorVersion: 1, ahead: ahead(refs("a", "n", "a"), refs("c"), 1)))
    check landed.moveTo == r("n")
    check fc.press(four, pdNext).target == r("a")   # targets again, from the answer

  test "a refused post releases the press that waited for it, and the screen stays":
    for i in 0 ..< 4: discard fc.press(three, pdNext)   # a, b, a; the fourth waits
    check fc.pending
    check fc.inFlight == 4
    fc.reconcileFailure()                 # the first post refused
    check fc.inFlight == 3
    check fc.pending                      # the fourth still waits
    fc.reconcileFailure()
    fc.reconcileFailure()
    fc.reconcileFailure()
    check not fc.pending
    check fc.inFlight == 0
    check fc.onScreen == r("a")
    fc.reconcileFailure()                 # nothing in flight: nothing happens
    check fc.inFlight == 0

  test "negative control: with no items, a press neither switches nor posts":
    let empty = snapshotOf()
    let p = fc.press(empty, pdNext)
    check not p.switched
    check not p.pending
    check not p.posts
    check not fc.press(empty, pdPrev).posts
    check fc.inFlight == 0

suite "the targets of the next presses: what aheadOf hands out":
  test "they are known and carry the version they were computed at":
    let a = aheadOf(refs("a", "b"), InboxCursor(), basedOn = 7)
    check a.known
    check a.basedOn == 7

suite "the cursor's wire shapes, read leniently":
  test "an item named as {server, id} keeps its server":
    let a = aheadFromJson(parseJson(
      """{"next": [{"server": "fleet-2", "id": "a@1"}], "prev": [], "basedOn": 1}"""))
    check a.next == @[InboxItemRef(server: "fleet-2", id: "a@1")]

  test "a null or empty id in a target list names no target":
    let a = aheadFromJson(parseJson(
      """{"next": [null, "a@1", ""], "prev": [{"id": ""}], "basedOn": 1}"""))
    check a.next == refs("a@1")
    check a.prev.len == 0

  test "an ahead that is not an object is not known":
    check not aheadFromJson(parseJson("[]")).known
    check not cursorAnswerFromJson(parseJson(
      """{"item": null, "cursorVersion": 1, "ahead": ["a@1"]}""")).ahead.known

  test "a frame's reasons keep only strings, and its cursors only objects":
    let n = inboxNoticeOf("changed", """{"epoch":"e1","seq":4,
      "reasons":["cursor", 3, null],
      "cursors":["default", {"name":"default","itemId":"a@1","cursorVersion":2}]}""", "e1:4")
    check n.reasons == @["cursor"]
    check n.cursors.len == 1
    check n.cursors[0].item == r("a@1")

suite "FastCursor: the targets held":
  setup:
    let three = snapshotOf("a", "b", "c")
    var fc = newFastCursor()
    discard fc.reconcileRead(CursorState(known: true, name: "default", cursorVersion: 0),
                     ahead(refs("a", "b", "a"), refs("c"), 0))

  test "Next from nothing pushes nothing onto the Prev targets":
    discard fc.press(three, pdNext)       # a, from nothing
    check fc.heldAhead.prev == refs("c")
    discard fc.press(three, pdNext)       # b, from a
    check fc.heldAhead.prev == refs("a", "c")
    check fc.press(three, pdPrev).target == r("a")

  test "the Prev targets held never exceed the depth the server hands out":
    discard fc.reconcileRead(CursorState(known: true, name: "default", cursorVersion: 1),
                     ahead(refs("a", "b", "a"), refs("c", "b", "a"), 1))
    discard fc.press(three, pdNext)       # a, from nothing
    discard fc.press(three, pdNext)       # b, from a
    check fc.heldAhead.prev == refs("a", "c", "b")
    check fc.heldAhead.prev.len == AheadDepth

  test "once a press waits, every press after it waits too, even one with a target held":
    let shrunk = snapshotOf("b", "c")     # Next's target `a` left
    check fc.press(shrunk, pdNext).pending
    let p = fc.press(shrunk, pdPrev)      # Prev still holds `c`
    check p.pending
    check not p.switched
    check fc.onScreen.isNone
    check p.post.landedOn == ""

  test "an answer that carries no targets keeps the targets held":
    discard fc.press(three, pdNext)       # a
    discard fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "a"),
      cursorVersion: 1))
    let p = fc.press(three, pdNext)
    check p.switched
    check p.target == r("b")
    check p.post.expectedVersion == 1

  test "an answer at the version held is taken: its targets and its version":
    fc.forgetAhead()
    check fc.press(three, pdNext).pending         # sent at 0
    # Nothing to move to on the server: the version does not move.
    discard fc.reconcileAnswer(CursorAnswer(hasItem: false, cursorVersion: 0,
      ahead: ahead(refs("b"), refs("c"), 0)))
    let p = fc.press(three, pdNext)
    check p.switched
    check p.target == r("b")
    check p.post.expectedVersion == 0

  test "a late answer older than the version held does not replace newer targets":
    discard fc.press(three, pdNext)       # a, sent at 0
    fc.reconcileFailure()                 # it timed out
    # Another device moved the cursor meanwhile.
    check fc.reconcileNotice(CursorNotice(name: "default", item: r("b"),
      cursorVersion: 3, ahead: ahead(refs("c", "a"), refs("a"), 3)), three).moveTo == r("b")
    let p = fc.press(three, pdNext)
    check p.target == r("c")
    check p.post.expectedVersion == 3
    # The first post's answer arrives after all, at the version it was made.
    discard fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "a"),
      cursorVersion: 1, ahead: ahead(refs("b"), refs("c"), 1)))
    let after = fc.press(three, pdNext)
    check after.target == r("a")          # from the targets of version 3
    check after.post.expectedVersion == 4

  test "a waiting press whose answer has no item leaves the screen where it is":
    var lone = newFastCursor()
    discard lone.press(three, pdNext)     # waits: nothing held
    check lone.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "a"),
      cursorVersion: 1)).moveTo == r("a")
    check lone.press(three, pdNext).pending
    let none = lone.reconcileAnswer(CursorAnswer(hasItem: false, cursorVersion: 1))
    check none.moveTo.isNone
    check lone.onScreen == r("a")

suite "FastCursor: stream notices and reads":
  setup:
    let three = snapshotOf("a", "b", "c")
    var fc = newFastCursor()
    discard fc.reconcileRead(CursorState(known: true, name: "default", cursorVersion: 0),
                     ahead(refs("a", "b", "a"), refs("c"), 0))

  test "a frame repeated at the version held is not newer":
    discard fc.reconcileNotice(CursorNotice(name: "default", item: r("b"),
      cursorVersion: 1, ahead: ahead(refs("a"), refs("c"), 1)), three)
    fc.forgetAhead()
    discard fc.reconcileNotice(CursorNotice(name: "default", item: r("b"),
      cursorVersion: 1, ahead: ahead(refs("a"), refs("c"), 1)), three)
    check not fc.heldAhead.known
    check fc.press(three, pdNext).pending

  test "a newer move to the item already on screen moves nothing":
    check fc.reconcileNotice(CursorNotice(name: "default", item: r("b"),
      cursorVersion: 1, ahead: ahead(refs("a"), refs("c"), 1)), three).moveTo == r("b")
    let again = fc.reconcileNotice(CursorNotice(name: "default", item: r("b"),
      cursorVersion: 2, ahead: ahead(refs("c"), refs("a"), 2)), three)
    check again.moveTo.isNone
    check fc.onScreen == r("b")
    check fc.press(three, pdNext).target == r("c")

  test "a read while a post is in flight changes nothing":
    discard fc.press(three, pdNext)       # a, in flight
    let read = fc.reconcileRead(CursorState(known: true, name: "default",
      item: r("c"), cursorVersion: 5), ahead(refs("b"), refs("a"), 5))
    check read.moveTo.isNone
    check fc.onScreen == r("a")
    check fc.heldAhead.next == refs("b", "a")

  test "a read at the version held takes its targets but never moves the screen":
    discard fc.press(three, pdNext)       # a
    # The server landed on `b` instead; the screen stays on `a`.
    discard fc.reconcileAnswer(CursorAnswer(hasItem: true, item: InboxItem(id: "b"),
      cursorVersion: 1, ahead: ahead(refs("c"), refs("b"), 1)))
    let read = fc.reconcileRead(CursorState(known: true, name: "default",
      item: r("b"), cursorVersion: 1), ahead(refs("a"), refs("c"), 1))
    check read.moveTo.isNone
    check fc.onScreen == r("a")
    check fc.heldAhead.next == refs("a")

  test "a read older than the version held changes nothing":
    discard fc.reconcileNotice(CursorNotice(name: "default", item: r("b"),
      cursorVersion: 3, ahead: ahead(refs("a"), refs("c"), 3)), three)
    let read = fc.reconcileRead(CursorState(known: true, name: "default",
      item: r("c"), cursorVersion: 1), ahead(refs("b"), refs("a"), 1))
    check read.moveTo.isNone
    check fc.onScreen == r("b")
    check fc.heldAhead.next == refs("a")
    check fc.press(three, pdNext).post.expectedVersion == 3

  test "a read that carries no cursor is not the cursor's":
    var lone = newFastCursor()
    check lone.reconcileRead(CursorState(), ahead(refs("a"), refs("c"), 4)).moveTo.isNone
    let p = lone.press(three, pdNext)
    check p.pending
    check p.post.expectedVersion == -1
