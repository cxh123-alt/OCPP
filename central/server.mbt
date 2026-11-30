// The central system side for 1.6J. The revision is bound per connection when
// the session opens (in OCPP the binding is the WebSocket subprotocol); it is
// never inferred from a payload shape.

///|
#derive(Debug, Eq)
pub(all) enum ProtocolVersion {
  V16
}

///|
#derive(Debug, Eq)
pub(all) struct StationRecord {
  id : String
  mut boots : Int32
  mut authorizes : Int32
  mut meters : Int32
  mut transactions : Int32
  mut last_status : String
}

///|
pub(all) struct Central {
  mut stations : Map[String, StationRecord]
  mut next_transaction : Int32
  mut clock : @schema.ClockTime
  mut next_call : Int32
  // A central-to-charge-point call is only meaningful until its reply arrives;
  // the table is what lets a late or duplicate reply be recognised as such.
  mut pending : @transport.Correlator
  mut reply_timeout : Int32
}

///|
pub fn Central::new(clock : @schema.ClockTime) -> Central {
  {
    stations: Map([]),
    next_transaction: 0,
    clock,
    next_call: 0,
    pending: @transport.Correlator::new(),
    reply_timeout: 30,
  }
}

///|
pub fn Central::station_count(self : Central) -> Int32 {
  self.stations.length()
}

///|
pub fn Central::transaction_count(self : Central) -> Int32 {
  self.next_transaction
}

///|
fn Central::record(self : Central, id : String) -> StationRecord {
  match self.stations.get(id) {
    Some(record) => record
    None => {
      let record : StationRecord = {
        id,
        boots: 0,
        authorizes: 0,
        meters: 0,
        transactions: 0,
        last_status: "Unknown",
      }
      self.stations.set(id, record)
      record
    }
  }
}

///|
pub fn Central::handle(
  self : Central,
  version : ProtocolVersion,
  text : String,
) -> Array[String] {
  let replies : Array[String] = []
  let frame = @wire.parse(text) catch { _ => return replies }
  match frame {
    @wire.Frame::Call(call) => {
      let answer = self.answer(version, call)
      match answer {
        Some(value) => replies.push(value)
        None => ()
      }
    }
    @wire.Frame::Result(result) =>
      // A reply is only accepted once, and only while the call is still open.
      ignore(self.pending.accept(result.id, self.clock.epoch()))
    @wire.Frame::Failure(failure) =>
      ignore(self.pending.accept(failure.id, self.clock.epoch()))
  }
  replies
}

///|
fn Central::answer(
  self : Central,
  version : ProtocolVersion,
  call : @wire.Call,
) -> String? {
  let payload = call.payload
  ignore(version)
  match call.action {
    "BootNotification" => {
      let record = self.record(station_id(payload))
      record.boots = record.boots + 1
      let body = @schema.obj([
        ("status", @schema.text("Accepted")),
        ("currentTime", @schema.text(self.clock.iso())),
        ("interval", @schema.integer(300)),
      ])
      Some(result_frame(call.id, body))
    }
    "Heartbeat" => {
      let body = @schema.obj([("currentTime", @schema.text(self.clock.iso()))])
      Some(result_frame(call.id, body))
    }
    "Authorize" => {
      let tag = @schema.get_string(payload, "idTag") catch { _ => "" }
      let accepted = tag != "BAD"
      let status = if accepted { "Accepted" } else { "Invalid" }
      Some(
        result_frame(
          call.id,
          @schema.obj([
            ("idTagInfo", @schema.obj([("status", @schema.text(status))])),
          ]),
        ),
      )
    }
    "StartTransaction" => {
      self.next_transaction = self.next_transaction + 1
      let record = self.record("station")
      record.transactions = record.transactions + 1
      let body = @schema.obj([
        ("transactionId", @schema.integer(self.next_transaction)),
        ("idTagInfo", @schema.obj([("status", @schema.text("Accepted"))])),
      ])
      Some(result_frame(call.id, body))
    }
    "StopTransaction" => {
      let record = self.record("station")
      record.transactions = record.transactions + 1
      Some(result_frame(call.id, @schema.empty()))
    }
    "MeterValues" => {
      let record = self.record("station")
      record.meters = record.meters + 1
      Some(result_frame(call.id, @schema.empty()))
    }
    "StatusNotification" => {
      let status = @schema.get_string(payload, "status") catch {
        _ => "Unknown"
      }
      let record = self.record("station")
      record.last_status = status
      Some(result_frame(call.id, @schema.empty()))
    }
    "DiagnosticsStatusNotification" =>
      Some(result_frame(call.id, @schema.empty()))
    "FirmwareStatusNotification" => Some(result_frame(call.id, @schema.empty()))
    "Reset" => {
      let body = @schema.obj([("status", @schema.text("Accepted"))])
      Some(result_frame(call.id, body))
    }
    "DataTransfer" => {
      let body = @schema.obj([("status", @schema.text("Accepted"))])
      Some(result_frame(call.id, body))
    }
    _ => Some(error_frame(call.id, "NotImplemented", "action not implemented"))
  }
}

///|
/// Build a central-to-charge-point call for the bound 1.6J session. The caller
/// writes the returned string to the transport; the station decodes it with the
/// same binding and answers with the same callId.
pub fn Central::command16(self : Central, request : @ocpp16.Request) -> String {
  self.next_call = self.next_call + 1
  let id = "cs-" + self.next_call.to_string()
  self.pending.expect(
    id,
    request.action(),
    self.clock.epoch(),
    self.reply_timeout,
  )
  @wire.encode(
    @wire.Frame::Call({
      id,
      action: request.action(),
      payload: request.to_json(),
    }),
  )
}

///|
/// How long a central-to-charge-point call may stay unanswered, in seconds.
pub fn Central::set_reply_timeout(self : Central, seconds : Int32) -> Unit {
  self.reply_timeout = seconds
}

///|
/// Calls that are still waiting for a reply.
pub fn Central::pending_count(self : Central) -> Int32 {
  self.pending.size()
}

///|
/// Match a CALLRESULT/CALLERROR against the calls this central sent. Returns the
/// matched call id; an unknown, expired, or already-used id returns None so a
/// late or duplicated reply cannot be dispatched twice.
pub fn Central::resolve_reply(self : Central, text : String) -> String? {
  let frame = @wire.parse(text) catch { _ => return None }
  let id = match frame {
    @wire.Frame::Result(result) => result.id
    @wire.Frame::Failure(failure) => failure.id
    _ => return None
  }
  match self.pending.accept(id, self.clock.epoch()) {
    Some(call) => Some(call.id)
    None => None
  }
}

///|
/// Drop calls whose deadline has passed and return their ids.
pub fn Central::expire_pending(self : Central) -> Array[String] {
  self.pending.expired(self.clock.epoch())
}

///|
fn station_id(payload : Json) -> String {
  let serial = @schema.opt_string(payload, "chargePointSerialNumber") catch {
    _ => None
  }
  match serial {
    Some(value) => value
    None =>
      @schema.get_string(payload, "chargePointModel") catch {
        _ => "unknown"
      }
  }
}

///|
fn result_frame(id : String, payload : Json) -> String {
  @wire.encode(@wire.Frame::Result({ id, payload, }))
}

///|
fn error_frame(id : String, code : String, description : String) -> String {
  @wire.encode(
    @wire.Frame::Failure({ id, code, description, details: @schema.empty(), }),
  )
}
