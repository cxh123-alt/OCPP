// A scripted charger talking to a scripted central system. This is the only
// place that knows both sides, which keeps the two state machines free of
// each other and makes the demo a plain function.

///|
#derive(Debug, Eq)
pub(all) struct Exchange {
  direction : String
  action : String
  text : String
}

///|
pub fn run(version : @station.Version, meter_rounds : Int32) -> Array[Exchange] {
  let clock : @schema.ClockTime = {
    year: 2026,
    month: 11,
    day: 7,
    hour: 5,
    minute: 0,
    second: 0,
  }
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-001", version),
    clock,
  )
  let central = @central.Central::new(clock)
  let proto = @central.V16
  let log : Array[Exchange] = []
  pump(log, session, central, proto, session.boot_frame())
  pump(log, session, central, proto, session.authorize_frame("TAG-1"))
  pump(log, session, central, proto, session.start_frame("TAG-1"))
  for round in 0..<meter_rounds {
    pump(
      log,
      session,
      central,
      proto,
      session.meter_frame(750 + round * 100, 60),
    )
  }
  pump(log, session, central, proto, session.stop_frame("Local", 0))
  pump(log, session, central, proto, session.status_frame())
  log
}

///|
/// Drive a remote start, metering and a remote stop through the real central
/// and station state machines. The transaction id used everywhere is the one
/// returned by the central's StartTransaction response.
pub fn run_remote_start(
  version : @station.Version,
  meter_rounds : Int32,
) -> Array[Exchange] {
  let clock : @schema.ClockTime = {
    year: 2026,
    month: 11,
    day: 7,
    hour: 5,
    minute: 0,
    second: 0,
  }
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-001", version),
    clock,
  )
  let central = @central.Central::new(clock)
  let proto = @central.V16
  let log : Array[Exchange] = []
  let remote_start = central.command16(
    @ocpp16.RemoteStartTransaction({ id_tag: "TAG-1", connector_id: Some(1), }),
  )
  record(log, "cs→cp", remote_start)
  for follow_up in session.handle(remote_start) {
    pump(log, session, central, proto, follow_up)
  }
  for round in 0..<meter_rounds {
    pump(
      log,
      session,
      central,
      proto,
      session.meter_frame(750 + round * 100, 60),
    )
  }
  let transaction_id = match session.cp.transaction_16 {
    Some(value) => value
    None => 0
  }
  let remote_stop = central.command16(
    @ocpp16.RemoteStopTransaction({ transaction_id, }),
  )
  record(log, "cs→cp", remote_stop)
  for follow_up in session.handle(remote_stop) {
    pump(log, session, central, proto, follow_up)
  }
  pump(log, session, central, proto, session.stop_frame("Remote", 0))
  log
}

///|
fn pump(
  log : Array[Exchange],
  session : @station.Session,
  central : @central.Central,
  version : @central.ProtocolVersion,
  outgoing : String,
) -> Unit {
  record(log, "cp→cs", outgoing)
  let replies = central.handle(version, outgoing)
  for reply in replies {
    record(log, "cs→cp", reply)
    let follow_ups = session.handle(reply)
    for follow_up in follow_ups {
      pump(log, session, central, version, follow_up)
    }
  }
}

///|
fn record(log : Array[Exchange], direction : String, text : String) -> Unit {
  log.push({ direction, action: action_of(text), text, })
}

///|
fn action_of(text : String) -> String {
  let frame = @wire.parse(text) catch { _ => return "unparseable" }
  match frame {
    @wire.Frame::Call(call) => call.action
    @wire.Frame::Result(_) => "result"
    @wire.Frame::Failure(_) => "error"
  }
}
