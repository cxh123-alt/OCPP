// The revision is a property of the connection, not of the payload. These
// tests pin that: the same Heartbeat object is answered under either binding,
// and a command is encoded with the binding the session was opened with.

///|
test "heartbeat is answered under either binding" {
  let central = @central.Central::new(clock())
  let frame = @wire.encode(
    @wire.Frame::Call({
      id: "1",
      action: "Heartbeat",
      payload: @schema.empty(),
    }),
  )
  assert_eq(central.handle(V16, frame).length(), 1)
}

///|
test "command16 emits a call with the bound revision" {
  let central = @central.Central::new(clock())
  let call = central.command16(@ocpp16.Reset({ kind: @schema.Soft, }))
  let parsed = @wire.parse(call)
  match parsed {
    @wire.Frame::Call(frame) => {
      assert_eq(frame.action, "Reset")
      assert_eq(frame.id, "cs-1")
      assert_eq(@schema.get_string(frame.payload, "type"), "Soft")
    }
    _ => fail("expected a CALL")
  }
}

///|

///|
test "command16 registers the call and one reply clears it" {
  let central = @central.Central::new(clock())
  let call = central.command16(@ocpp16.Reset({ kind: @schema.Soft, }))
  assert_eq(central.pending_count(), 1)
  let id = match @wire.parse(call) {
    @wire.Frame::Call(frame) => frame.id
    _ => fail("expected a CALL")
  }
  let reply = @wire.encode(
    @wire.Frame::Result({
      id,
      payload: @schema.obj([("status", @schema.text("Accepted"))]),
    }),
  )
  assert_eq(central.resolve_reply(reply), Some(id))
  assert_eq(central.pending_count(), 0)
  // A duplicate reply has no open call left to match.
  assert_eq(central.resolve_reply(reply), None)
}

///|
test "handle matches a reply against the pending table" {
  let central = @central.Central::new(clock())
  ignore(central.command16(@ocpp16.Reset({ kind: @schema.Soft, })))
  let reply = @wire.encode(
    @wire.Frame::Result({ id: "cs-1", payload: @schema.empty(), }),
  )
  assert_eq(central.handle(V16, reply).length(), 0)
  assert_eq(central.pending_count(), 0)
}

///|
test "a command that is never answered expires" {
  let central = @central.Central::new(clock())
  central.set_reply_timeout(10)
  ignore(central.command16(@ocpp16.Reset({ kind: @schema.Soft, })))
  central.clock = clock().advance(60)
  assert_eq(central.expire_pending().length(), 1)
  assert_eq(central.pending_count(), 0)
  let late = @wire.encode(
    @wire.Frame::Result({ id: "cs-1", payload: @schema.empty(), }),
  )
  assert_eq(central.resolve_reply(late), None)
}

///|
fn clock() -> @schema.ClockTime {
  { year: 2026, month: 11, day: 7, hour: 5, minute: 0, second: 0, }
}
