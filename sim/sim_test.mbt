// The scripted run is the closest thing to an integration test: two real
// state machines, real frames, no mocks.

///|
test "1.6 session walks boot to status" {
  let log = @sim.run(@station.Version::V16, 3)
  assert_true(log.length() >= 12)
  assert_eq(log[0].action, "BootNotification")
  assert_eq(log[0].direction, "cp→cs")
  let mut stops = 0
  for item in log {
    if item.action == "StopTransaction" {
      stops = stops + 1
    }
  }
  assert_eq(stops, 1)
}

///|

///|
test "every central reply follows a charge point call" {
  let log = @sim.run(@station.Version::V16, 1)
  let mut index = 0
  while index + 1 < log.length() {
    assert_eq(log[index].direction, "cp→cs")
    assert_eq(log[index + 1].direction, "cs→cp")
    index = index + 2
  }
}

///|
fn reply_status(text : String) -> String {
  let frame = @wire.parse(text) catch { _ => return "" }
  match frame {
    @wire.Frame::Result(result) =>
      @schema.get_string(result.payload, "status") catch {
        _ => ""
      }
    _ => ""
  }
}

///|
test "remote start uses the central transaction id end to end" {
  let clock : @schema.ClockTime = {
    year: 2026,
    month: 11,
    day: 7,
    hour: 5,
    minute: 0,
    second: 0,
  }
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-RS", @station.Version::V16),
    clock,
  )
  let central = @central.Central::new(clock)
  let remote = central.command16(
    @ocpp16.RemoteStartTransaction({ id_tag: "TAG-1", connector_id: Some(1), }),
  )
  let replies = session.handle(remote)
  assert_eq(replies.length(), 2)
  assert_eq(reply_status(replies[0]), "Accepted")
  // No transaction id exists until the central answers StartTransaction.
  assert_true(session.cp.transaction_16 is None)
  assert_eq(central.handle(@central.V16, replies[0]).length(), 0)
  let start_result = central.handle(@central.V16, replies[1])
  assert_eq(start_result.length(), 1)
  let transaction_id = match @wire.parse(start_result[0]) {
    @wire.Frame::Result(result) => {
      let response = @ocpp16.StartTransactionResponse::from_json(result.payload) catch {
        _ => fail("expected a StartTransaction response")
      }
      response.transaction_id
    }
    _ => fail("expected a CALLRESULT")
  }
  assert_eq(transaction_id, 1)
  ignore(session.handle(start_result[0]))
  assert_eq(session.cp.transaction_16, Some(1))
  assert_true(session.cp.is_charging())
  // Metering carries the transaction id assigned by the central.
  let meter = session.meter_frame(1000, 60)
  match @wire.parse(meter) {
    @wire.Frame::Call(call) => {
      let payload = @ocpp16.MeterValues::from_json(call.payload) catch {
        _ => fail("expected MeterValues payload")
      }
      assert_eq(payload.transaction_id, Some(1))
    }
    _ => fail("expected a MeterValues call")
  }
  ignore(central.handle(@central.V16, meter))
  // Remote stop names the central transaction id and the stop frame keeps it.
  let stop_cmd = central.command16(
    @ocpp16.RemoteStopTransaction({ transaction_id: 1, }),
  )
  let stop_replies = session.handle(stop_cmd)
  assert_eq(stop_replies.length(), 1)
  assert_eq(reply_status(stop_replies[0]), "Accepted")
  ignore(central.handle(@central.V16, stop_replies[0]))
  let stop = session.stop_frame("Remote", 0)
  match @wire.parse(stop) {
    @wire.Frame::Call(call) => {
      let payload = @ocpp16.StopTransaction::from_json(call.payload) catch {
        _ => fail("expected StopTransaction payload")
      }
      assert_eq(payload.transaction_id, 1)
    }
    _ => fail("expected a StopTransaction call")
  }
  ignore(central.handle(@central.V16, stop))
}

///|
test "remote start script logs one transaction with the central id" {
  let log = @sim.run_remote_start(@station.Version::V16, 2)
  let mut remote_starts = 0
  let mut starts = 0
  let mut meters = 0
  let mut remote_stops = 0
  let mut stops = 0
  for item in log {
    if item.action == "RemoteStartTransaction" {
      remote_starts = remote_starts + 1
    } else if item.action == "StartTransaction" {
      starts = starts + 1
    } else if item.action == "MeterValues" {
      meters = meters + 1
      match @wire.parse(item.text) {
        @wire.Frame::Call(call) => {
          let payload = @ocpp16.MeterValues::from_json(call.payload) catch {
            _ => fail("expected MeterValues payload")
          }
          assert_eq(payload.transaction_id, Some(1))
        }
        _ => fail("expected a MeterValues call")
      }
    } else if item.action == "RemoteStopTransaction" {
      remote_stops = remote_stops + 1
    } else if item.action == "StopTransaction" {
      stops = stops + 1
      match @wire.parse(item.text) {
        @wire.Frame::Call(call) => {
          let payload = @ocpp16.StopTransaction::from_json(call.payload) catch {
            _ => fail("expected StopTransaction payload")
          }
          assert_eq(payload.transaction_id, 1)
        }
        _ => fail("expected a StopTransaction call")
      }
    }
  }
  assert_eq(remote_starts, 1)
  assert_eq(starts, 1)
  assert_eq(meters, 2)
  assert_eq(remote_stops, 1)
  assert_eq(stops, 1)
}
