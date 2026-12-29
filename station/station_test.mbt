// Charge point tests. They look at the text produced, because that text is
// what a real central system would receive.

///|
fn clock() -> @schema.ClockTime {
  { year: 2026, month: 11, day: 7, hour: 5, minute: 0, second: 0, }
}

///|
/// Deliver the central system's StartTransaction result to the session.
fn accept_start(
  session : @station.Session,
  request : String,
  transaction_id : Int32,
) -> Unit {
  let frame = @wire.parse(request) catch { _ => return }
  match frame {
    @wire.Frame::Call(call) => {
      let payload : @ocpp16.StartTransactionResponse = {
        transaction_id,
        id_tag_info: {
          status: @schema.AuthorizationStatus::Accepted,
          expiry_date: None,
          parent_id_tag: None,
        },
      }
      let reply = @wire.encode(
        @wire.Frame::Result({ id: call.id, payload: payload.to_json(), }),
      )
      ignore(session.handle(reply))
    }
    _ => ()
  }
}

///|
test "1.6 boot carries the model and vendor" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-1", @station.Version::V16),
    clock(),
  )
  let text = session.boot_frame()
  let frame = @wire.parse(text) catch { _ => fail("expected a frame") }
  match frame {
    @wire.Frame::Call(call) => {
      assert_eq(call.action, "BootNotification")
      assert_eq(@schema.get_string(call.payload, "chargePointModel"), "MC-7")
    }
    _ => fail("expected a call")
  }
}

///|
test "starting a transaction waits for the central transaction id" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-3", @station.Version::V16),
    clock(),
  )
  let text = session.start_frame("TAG-1")
  match @wire.parse(text) {
    @wire.Frame::Call(call) => assert_eq(call.action, "StartTransaction")
    _ => fail("expected a call")
  }
  // Sending StartTransaction alone must not invent a live transaction.
  assert_true(!session.cp.is_charging())
  assert_true(session.cp.transaction_16 is None)
  assert_eq(session.cp.connector, @schema.ConnectorStatus::Preparing)
  // The central system's result installs the transaction id.
  accept_start(session, text, 5)
  assert_true(session.cp.is_charging())
  assert_eq(session.cp.transaction_label(), "5")
}

///|
test "meter values accumulate energy" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-4", @station.Version::V16),
    clock(),
  )
  let start = session.start_frame("TAG-1")
  accept_start(session, start, 7)
  ignore(session.meter_frame(2500, 60))
  assert_eq(session.cp.meter_wh, 2500)
  assert_eq(session.clock.iso(), "2026-11-07T05:01:00Z")
}

///|
test "a remote start is answered with a status" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-5", @station.Version::V16),
    clock(),
  )
  let command = @wire.encode(
    @wire.Frame::Call({
      id: "cs-1",
      action: "RemoteStartTransaction",
      payload: @schema.obj([("idTag", @schema.text("TAG-1"))]),
    }),
  )
  let replies = session.handle(command)
  // The answer is Accepted followed by the StartTransaction call; no fixed
  // local transaction id is assigned while the central has not replied.
  assert_eq(replies.length(), 2)
  match @wire.parse(replies[0]) {
    @wire.Frame::Result(result) =>
      assert_eq(@schema.get_string(result.payload, "status"), "Accepted")
    _ => fail("expected a result")
  }
  match @wire.parse(replies[1]) {
    @wire.Frame::Call(call) => {
      assert_eq(call.action, "StartTransaction")
      let start = @ocpp16.StartTransaction::from_json(call.payload) catch {
        _ => fail("expected StartTransaction payload")
      }
      assert_eq(start.id_tag, "TAG-1")
    }
    _ => fail("expected a StartTransaction call")
  }
  assert_true(!session.cp.is_charging())
  assert_true(session.cp.transaction_16 is None)
  // Only the central's StartTransaction result makes it a live transaction.
  accept_start(session, replies[1], 9)
  assert_true(session.cp.is_charging())
  assert_eq(session.cp.transaction_label(), "9")
}

///|
test "an unknown command is refused" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-6", @station.Version::V16),
    clock(),
  )
  let command = @wire.encode(
    @wire.Frame::Call({
      id: "cs-2",
      action: "UnlockCable",
      payload: @schema.obj([]),
    }),
  )
  let replies = session.handle(command)
  match @wire.parse(replies[0]) {
    @wire.Frame::Failure(error) => assert_eq(error.code, "NotSupported")
    _ => fail("expected an error")
  }
}

///|
test "get configuration returns typed keys" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-7", @station.Version::V16),
    clock(),
  )
  let command = @wire.encode(
    @wire.Frame::Call({
      id: "cs-3",
      action: "GetConfiguration",
      payload: @schema.obj([
        ("key", Json::array([@schema.text("WebSocketPingInterval")])),
      ]),
    }),
  )
  let replies = session.handle(command)
  assert_eq(replies.length(), 1)
  match @wire.parse(replies[0]) {
    @wire.Frame::Result(result) => {
      let keys = @schema.get_array(result.payload, "configurationKey")
      assert_eq(keys.length(), 1)
    }
    _ => fail("expected a result")
  }
}

///|

///|
test "get diagnostics returns a file name" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-9", @station.Version::V16),
    clock(),
  )
  let command = @wire.encode(
    @wire.Frame::Call({
      id: "cs-5",
      action: "GetDiagnostics",
      payload: @schema.obj([("location", @schema.text("ftp://logs.example/"))]),
    }),
  )
  let replies = session.handle(command)
  match @wire.parse(replies[0]) {
    @wire.Frame::Result(result) =>
      assert_eq(
        @schema.get_string(result.payload, "fileName"),
        "diag-20261107.log",
      )
    _ => fail("expected a result")
  }
}

///|
fn local_list_call(id : String, version : Int32) -> String {
  @wire.encode(
    @wire.Frame::Call({
      id,
      action: "SendLocalList",
      payload: @schema.obj([
        ("listVersion", @schema.integer(version)),
        ("updateType", @schema.text("Full")),
        (
          "localAuthorizationList",
          Json::array([
            @schema.obj([
              ("idTag", @schema.text("TAG-1")),
              ("idTagInfo", @schema.obj([("status", @schema.text("Accepted"))])),
            ]),
            @schema.obj([
              ("idTag", @schema.text("TAG-2")),
              ("idTagInfo", @schema.obj([("status", @schema.text("Accepted"))])),
            ]),
          ]),
        ),
      ]),
    }),
  )
}

///|
test "local list version follows SendLocalList" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-10", @station.Version::V16),
    clock(),
  )
  ignore(session.handle(local_list_call("1", 4)))
  assert_eq(session.cp.local_list_version(), 4)
  assert_eq(session.cp.local_list.length(), 2)
}

///|
test "reservation is stored and cancelled" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-11", @station.Version::V16),
    clock(),
  )
  let reserve = @wire.encode(
    @wire.Frame::Call({
      id: "2",
      action: "ReserveNow",
      payload: @schema.obj([
        ("connectorId", @schema.integer(1)),
        ("expiryDate", @schema.text("2026-11-07T07:00:00Z")),
        ("idTag", @schema.text("TAG-1")),
        ("reservationId", @schema.integer(9)),
      ]),
    }),
  )
  ignore(session.handle(reserve))
  assert_eq(session.cp.reservation_count(), 1)
  let cancel = @wire.encode(
    @wire.Frame::Call({
      id: "3",
      action: "CancelReservation",
      payload: @schema.obj([("reservationId", @schema.integer(9))]),
    }),
  )
  ignore(session.handle(cancel))
  assert_eq(session.cp.reservation_count(), 0)
}

///|
test "composite schedule returns the stored profile" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-12", @station.Version::V16),
    clock(),
  )
  let set = @wire.encode(
    @wire.Frame::Call({
      id: "4",
      action: "SetChargingProfile",
      payload: @schema.obj([
        ("connectorId", @schema.integer(1)),
        (
          "csChargingProfiles",
          @schema.obj([
            ("chargingProfileId", @schema.integer(1)),
            ("stackLevel", @schema.integer(0)),
            ("chargingProfilePurpose", @schema.text("TxDefaultProfile")),
            ("chargingProfileKind", @schema.text("Absolute")),
            (
              "chargingSchedule",
              @schema.obj([
                ("chargingRateUnit", @schema.text("A")),
                (
                  "chargingSchedulePeriod",
                  Json::array([
                    @schema.obj([
                      ("startPeriod", @schema.integer(0)),
                      ("limit", @schema.number(16.0)),
                    ]),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ]),
    }),
  )
  ignore(session.handle(set))
  assert_true(
    session.cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) is Some(_),
  )
  let get = @wire.encode(
    @wire.Frame::Call({
      id: "5",
      action: "GetCompositeSchedule",
      payload: @schema.obj([
        ("connectorId", @schema.integer(1)),
        ("duration", @schema.integer(3600)),
      ]),
    }),
  )
  ignore(session.handle(get))
  assert_true(
    session.cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) is Some(_),
  )
}

///|
test "composite schedule without any profile is rejected" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-48", @station.Version::V16),
    clock(),
  )
  let get = @wire.encode(
    @wire.Frame::Call({
      id: "6",
      action: "GetCompositeSchedule",
      payload: @schema.obj([
        ("connectorId", @schema.integer(1)),
        ("duration", @schema.integer(3600)),
      ]),
    }),
  )
  let replies = session.handle(get)
  assert_eq(status_of(replies[0]), "Rejected")
  match @wire.parse(replies[0]) {
    @wire.Frame::Result(result) => {
      let payload = @ocpp16.GetCompositeScheduleResponse::from_json(
        result.payload,
      )
      assert_true(payload.charging_schedule is None)
    }
    _ => fail("expected a CALLRESULT")
  }
}

///|
test "reservation on an occupied connector is refused" {
  let cp = @station.ChargePoint::new("CP-13", @station.Version::V16)
  cp.begin_transaction(1)
  assert_eq(cp.reserve(1, "2026-11-07T07:00:00Z", 1), "Occupied")
  assert_eq(cp.reservation_count(), 0)
}

///|
test "a faulted connector reports Faulted on reservation" {
  let cp = @station.ChargePoint::new("CP-47", @station.Version::V16)
  cp.connector = @schema.ConnectorStatus::Faulted
  assert_eq(cp.reserve(1, "2026-11-07T07:00:00Z", 1), "Faulted")
  assert_eq(cp.reservation_count(), 0)
}

///|
test "second reservation on the same connector is refused" {
  let cp = @station.ChargePoint::new("CP-14", @station.Version::V16)
  assert_eq(cp.reserve(1, "2026-11-07T07:00:00Z", 1), "Accepted")
  assert_eq(cp.reserve(2, "2026-11-07T08:00:00Z", 1), "Occupied")
  assert_eq(cp.reservation_count(), 1)
}

///|
test "higher stack level wins the composite schedule" {
  let cp = @station.ChargePoint::new("CP-15", @station.Version::V16)
  cp.set_profile(1, low_profile())
  cp.set_profile(1, high_profile())
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
  assert_eq(cp.clear_profiles(None, Some(1), None, None), 2)
  assert_true(cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) is None)
}

///|
/// A base profile that stays valid for the whole test session: `duration` is
/// counted from the moment the window opens, so a short value would make the
/// base profile vanish at the same instant a stacked profile expires.
fn low_profile() -> @ocpp16.ChargingProfile {
  {
    charging_profile_id: 1,
    transaction_id: None,
    stack_level: 0,
    charging_profile_purpose: "TxDefaultProfile",
    charging_profile_kind: "Absolute",
    recurrency_kind: None,
    valid_from: None,
    valid_to: None,
    charging_schedule: {
      duration: Some(86400),
      start_schedule: None,
      charging_rate_unit: "A",
      charging_schedule_period: [
        { start_period: 0, limit: 16.0, number_phases: None, },
      ],
      min_charging_rate: None,
    },
  }
}

///|
fn high_profile() -> @ocpp16.ChargingProfile {
  {
    charging_profile_id: 2,
    transaction_id: None,
    stack_level: 1,
    charging_profile_purpose: "TxDefaultProfile",
    charging_profile_kind: "Absolute",
    recurrency_kind: None,
    valid_from: None,
    valid_to: None,
    charging_schedule: {
      duration: Some(86400),
      start_schedule: None,
      charging_rate_unit: "A",
      charging_schedule_period: [
        { start_period: 0, limit: 10.0, number_phases: None, },
      ],
      min_charging_rate: None,
    },
  }
}

///|
test "an expired high profile falls back to the lower one" {
  let cp = @station.ChargePoint::new("CP-16", @station.Version::V16)
  cp.set_profile(1, low_profile())
  cp.set_profile(1, expiring_high_profile())
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected the high profile")
  }
  match cp.composite_schedule(1, "2026-11-07T07:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 16.0)
    None => fail("expected the lower profile after expiry")
  }
}

///|
/// A profile that is active from 04:00 to 06:00. `duration` is the schedule
/// length counted from `validFrom`, so it has to cover the whole two hours.
fn expiring_high_profile() -> @ocpp16.ChargingProfile {
  {
    charging_profile_id: 3,
    transaction_id: None,
    stack_level: 1,
    charging_profile_purpose: "TxDefaultProfile",
    charging_profile_kind: "Absolute",
    recurrency_kind: None,
    valid_from: Some("2026-11-07T04:00:00Z"),
    valid_to: Some("2026-11-07T06:00:00Z"),
    charging_schedule: {
      duration: Some(7200),
      start_schedule: None,
      charging_rate_unit: "A",
      charging_schedule_period: [
        { start_period: 0, limit: 10.0, number_phases: None, },
      ],
      min_charging_rate: None,
    },
  }
}

///|
test "clearing an absent profile reports Unknown" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-17", @station.Version::V16),
    clock(),
  )
  let clear = @wire.encode(
    @wire.Frame::Call({
      id: "6",
      action: "ClearChargingProfile",
      payload: @schema.obj([("connectorId", @schema.integer(1))]),
    }),
  )
  let replies = session.handle(clear)
  assert_eq(replies.length(), 1)
  let frame = @wire.parse(replies[0])
  match frame {
    @wire.Frame::Result(result) =>
      assert_eq(@schema.get_string(result.payload, "status"), "Unknown")
    _ => fail("expected a CALLRESULT")
  }
}

///|
test "composite covers the duration and falls back mid-window" {
  let cp = @station.ChargePoint::new("CP-18", @station.Version::V16)
  cp.set_profile(1, low_profile())
  cp.set_profile(1, expiring_high_profile())
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 7200) {
    Some(schedule) => {
      assert_eq(schedule.charging_schedule_period.length(), 2)
      assert_eq(schedule.charging_schedule_period[0].start_period, 0)
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
      assert_eq(schedule.charging_schedule_period[1].start_period, 3600)
      assert_eq(schedule.charging_schedule_period[1].limit, 16.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
test "composite keeps schedule period boundaries" {
  let cp = @station.ChargePoint::new("CP-19", @station.Version::V16)
  cp.set_profile(1, two_period_profile())
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => {
      assert_eq(schedule.charging_schedule_period.length(), 2)
      assert_eq(schedule.charging_schedule_period[0].limit, 16.0)
      assert_eq(schedule.charging_schedule_period[1].start_period, 1800)
      assert_eq(schedule.charging_schedule_period[1].limit, 8.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
fn two_period_profile() -> @ocpp16.ChargingProfile {
  {
    charging_profile_id: 4,
    transaction_id: None,
    stack_level: 0,
    charging_profile_purpose: "TxDefaultProfile",
    charging_profile_kind: "Absolute",
    recurrency_kind: None,
    valid_from: None,
    valid_to: None,
    charging_schedule: {
      duration: Some(3600),
      start_schedule: None,
      charging_rate_unit: "A",
      charging_schedule_period: [
        { start_period: 0, limit: 16.0, number_phases: None, },
        { start_period: 1800, limit: 8.0, number_phases: None, },
      ],
      min_charging_rate: None,
    },
  }
}

///|
test "configuration changes are stored and returned" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-20", @station.Version::V16),
    clock(),
  )
  let change = @wire.encode(
    @wire.Frame::Call({
      id: "7",
      action: "ChangeConfiguration",
      payload: @schema.obj([
        ("key", @schema.text("MeterValueSampleInterval")),
        ("value", @schema.text("120")),
      ]),
    }),
  )
  ignore(session.handle(change))
  let get = @wire.encode(
    @wire.Frame::Call({
      id: "8",
      action: "GetConfiguration",
      payload: @schema.empty(),
    }),
  )
  let replies = session.handle(get)
  assert_eq(replies.length(), 1)
}

///|
test "unavailable connector refuses a reservation" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-21", @station.Version::V16),
    clock(),
  )
  let change = @wire.encode(
    @wire.Frame::Call({
      id: "9",
      action: "ChangeAvailability",
      payload: @schema.obj([
        ("connectorId", @schema.integer(1)),
        ("type", @schema.text("Inoperative")),
      ]),
    }),
  )
  ignore(session.handle(change))
  let reserve = @wire.encode(
    @wire.Frame::Call({
      id: "10",
      action: "ReserveNow",
      payload: @schema.obj([
        ("connectorId", @schema.integer(1)),
        ("expiryDate", @schema.text("2026-11-07T07:00:00Z")),
        ("idTag", @schema.text("TAG-1")),
        ("reservationId", @schema.integer(1)),
      ]),
    }),
  )
  let replies = session.handle(reserve)
  let frame = @wire.parse(replies[0])
  match frame {
    @wire.Frame::Result(result) =>
      assert_eq(@schema.get_string(result.payload, "status"), "Unavailable")
    _ => fail("expected a CALLRESULT")
  }
}

///|
test "clear cache empties the authorization cache" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-22", @station.Version::V16),
    clock(),
  )
  ignore(session.authorize_frame("TAG-1"))
  assert_eq(session.cp.cache_size(), 1)
  let clear = @wire.encode(
    @wire.Frame::Call({
      id: "11",
      action: "ClearCache",
      payload: @schema.empty(),
    }),
  )
  ignore(session.handle(clear))
  assert_eq(session.cp.cache_size(), 0)
}

///|
test "reset clears the transaction and connector state" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-23", @station.Version::V16),
    clock(),
  )
  session.cp.begin_transaction(5)
  let reset = @wire.encode(
    @wire.Frame::Call({
      id: "12",
      action: "Reset",
      payload: @schema.obj([("type", @schema.text("Soft"))]),
    }),
  )
  ignore(session.handle(reset))
  assert_true(session.cp.transaction_16 is None)
  assert_eq(session.cp.connector, @schema.ConnectorStatus::Available)
}

///|
test "update firmware stores the request" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-24", @station.Version::V16),
    clock(),
  )
  let update = @wire.encode(
    @wire.Frame::Call({
      id: "13",
      action: "UpdateFirmware",
      payload: @schema.obj([
        ("location", @schema.text("https://example.com/fw.bin")),
        ("retrieveDate", @schema.text("2026-11-07T06:00:00Z")),
      ]),
    }),
  )
  ignore(session.handle(update))
  assert_true(session.cp.firmware() is Some(_))
}

///|
fn simple_profile(purpose : String, limit : Double) -> @ocpp16.ChargingProfile {
  {
    charging_profile_id: 9,
    transaction_id: None,
    stack_level: 0,
    charging_profile_purpose: purpose,
    charging_profile_kind: "Absolute",
    recurrency_kind: None,
    valid_from: None,
    valid_to: None,
    charging_schedule: {
      duration: Some(86400),
      start_schedule: None,
      charging_rate_unit: "A",
      charging_schedule_period: [
        { start_period: 0, limit, number_phases: None, },
      ],
      min_charging_rate: None,
    },
  }
}

///|
/// A single-period absolute profile with an explicit id, so updates to the
/// same charge point cap (same purpose, same stack level) can be expressed.
fn named_profile(
  id : Int32,
  purpose : String,
  limit : Double,
) -> @ocpp16.ChargingProfile {
  let profile = simple_profile(purpose, limit)
  { ..profile, charging_profile_id: id, }
}

///|
test "station maximum caps a higher transaction profile" {
  let cp = @station.ChargePoint::new("CP-25", @station.Version::V16)
  cp.set_profile(0, simple_profile("ChargePointMaxProfile", 16.0))
  cp.set_profile(1, simple_profile("TxProfile", 32.0))
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 16.0)
    None => fail("expected a composite schedule")
  }
}

///|
test "transaction profile below the station maximum wins" {
  let cp = @station.ChargePoint::new("CP-26", @station.Version::V16)
  cp.set_profile(0, simple_profile("ChargePointMaxProfile", 16.0))
  cp.set_profile(1, simple_profile("TxProfile", 10.0))
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
}

///|
test "tx profile overrides tx default and is capped by the station" {
  let cp = @station.ChargePoint::new("CP-27", @station.Version::V16)
  cp.set_profile(0, simple_profile("ChargePointMaxProfile", 16.0))
  cp.set_profile(1, simple_profile("TxDefaultProfile", 20.0))
  cp.set_profile(1, simple_profile("TxProfile", 12.0))
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 12.0)
    None => fail("expected a composite schedule")
  }
}

///|
fn list_frame(
  id : String,
  version : Int32,
  update_type : String,
  entries : Array[Json],
) -> String {
  @wire.encode(
    @wire.Frame::Call({
      id,
      action: "SendLocalList",
      payload: @schema.obj([
        ("listVersion", @schema.integer(version)),
        ("updateType", @schema.text(update_type)),
        ("localAuthorizationList", Json::array(entries)),
      ]),
    }),
  )
}

///|
test "differential local list upserts and removes" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-28", @station.Version::V16),
    clock(),
  )
  ignore(session.handle(local_list_call("20", 1)))
  let diff = list_frame("21", 2, "Differential", [
    @schema.obj([
      ("idTag", @schema.text("TAG-3")),
      ("idTagInfo", @schema.obj([("status", @schema.text("Accepted"))])),
    ]),
    @schema.obj([("idTag", @schema.text("TAG-1"))]),
  ])
  ignore(session.handle(diff))
  assert_eq(session.cp.local_list_version(), 2)
  assert_eq(session.cp.local_list.length(), 2)
  let stale = list_frame("22", 2, "Differential", [
    @schema.obj([
      ("idTag", @schema.text("TAG-4")),
      ("idTagInfo", @schema.obj([("status", @schema.text("Accepted"))])),
    ]),
  ])
  let replies = session.handle(stale)
  let frame = @wire.parse(replies[0])
  match frame {
    @wire.Frame::Result(result) =>
      assert_eq(@schema.get_string(result.payload, "status"), "VersionMismatch")
    _ => fail("expected a CALLRESULT")
  }
}

///|
test "expired reservations are released before a new one" {
  let cp = @station.ChargePoint::new("CP-29", @station.Version::V16)
  assert_eq(cp.reserve(1, "2026-11-07T05:00:00Z", 1), "Accepted")
  assert_eq(cp.release_expired("2026-11-07T06:00:00Z"), 1)
  assert_eq(cp.reserve(2, "2026-11-07T07:00:00Z", 1), "Accepted")
  assert_eq(cp.reservation_count(), 1)
}

///|
test "reservation expiry is compared as an instant across time zones" {
  let cp = @station.ChargePoint::new("CP-46", @station.Version::V16)
  // 13:00+08:00 is 05:00Z, so it is already past at 05:30Z even though the
  // string sorts after "05:30Z".
  assert_eq(cp.reserve(1, "2026-11-07T13:00:00+08:00", 1), "Accepted")
  assert_eq(cp.release_expired("2026-11-07T05:30:00Z"), 1)
  assert_eq(cp.reservation_count(), 0)

  // The same offset is still in the future at 04:30Z.
  assert_eq(cp.reserve(2, "2026-11-07T13:00:00+08:00", 1), "Accepted")
  assert_eq(cp.release_expired("2026-11-07T04:30:00Z"), 0)
  assert_eq(cp.reservation_count(), 1)

  // Malformed timestamps are kept rather than silently expiring a booking.
  assert_eq(cp.reserve(3, "not-a-timestamp", 1), "Occupied")
  ignore(cp.cancel_reservation(2))
  assert_eq(cp.reserve(3, "not-a-timestamp", 1), "Accepted")
  assert_eq(cp.release_expired("2026-11-07T06:00:00Z"), 0)
  assert_eq(cp.reservation_count(), 1)
}

///|
fn profile_in_unit(
  purpose : String,
  limit : Double,
  unit : String,
  phases : Int32,
) -> @ocpp16.ChargingProfile {
  {
    charging_profile_id: 10,
    transaction_id: None,
    stack_level: 0,
    charging_profile_purpose: purpose,
    charging_profile_kind: "Absolute",
    recurrency_kind: None,
    valid_from: None,
    valid_to: None,
    charging_schedule: {
      duration: Some(3600),
      start_schedule: None,
      charging_rate_unit: unit,
      charging_schedule_period: [
        { start_period: 0, limit, number_phases: Some(phases), },
      ],
      min_charging_rate: None,
    },
  }
}

///|
test "mixed units are converted through the station voltage" {
  let cp = @station.ChargePoint::new("CP-30", @station.Version::V16)
  cp.set_profile(0, profile_in_unit("ChargePointMaxProfile", 3680.0, "W", 1))
  cp.set_profile(1, profile_in_unit("TxProfile", 10.0, "A", 1))
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => {
      assert_eq(schedule.charging_rate_unit, "A")
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
test "data transfer only accepts registered vendors" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-31", @station.Version::V16),
    clock(),
  )
  let frame = @wire.encode(
    @wire.Frame::Call({
      id: "30",
      action: "DataTransfer",
      payload: @schema.obj([("vendorId", @schema.text("com.example"))]),
    }),
  )
  let replies = session.handle(frame)
  match @wire.parse(replies[0]) {
    @wire.Frame::Result(result) =>
      assert_eq(@schema.get_string(result.payload, "status"), "UnknownVendorId")
    _ => fail("expected a CALLRESULT")
  }
  session.cp.register_vendor("com.example")
  let replies2 = session.handle(frame)
  match @wire.parse(replies2[0]) {
    @wire.Frame::Result(result) =>
      assert_eq(@schema.get_string(result.payload, "status"), "Accepted")
    _ => fail("expected a CALLRESULT")
  }
}

///|
test "remote trigger records the requested message" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-32", @station.Version::V16),
    clock(),
  )
  let frame = @wire.encode(
    @wire.Frame::Call({
      id: "31",
      action: "TriggerMessage",
      payload: @schema.obj([("requestedMessage", @schema.text("MeterValues"))]),
    }),
  )
  ignore(session.handle(frame))
  assert_eq(session.cp.last_trigger(), Some("MeterValues"))
}

///|
test "firmware status frame updates the stored status" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-33", @station.Version::V16),
    clock(),
  )
  let frame = session.firmware_status_frame("Downloading")
  assert_true(frame.contains("FirmwareStatusNotification"))
  assert_eq(session.cp.firmware_status(), "Downloading")
}

///|
test "phase count decides whether a transaction profile is capped" {
  let three_phase = @station.ChargePoint::new("CP-34", @station.Version::V16)
  three_phase.set_profile(
    0,
    profile_in_unit("ChargePointMaxProfile", 16.0, "A", 3),
  )
  three_phase.set_profile(1, profile_in_unit("TxProfile", 32.0, "A", 3))
  match three_phase.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => {
      assert_eq(schedule.charging_schedule_period[0].limit, 16.0)
      assert_eq(schedule.charging_schedule_period[0].number_phases, Some(3))
    }
    None => fail("expected a composite schedule")
  }
  let one_phase = @station.ChargePoint::new("CP-35", @station.Version::V16)
  one_phase.set_profile(
    0,
    profile_in_unit("ChargePointMaxProfile", 16.0, "A", 3),
  )
  one_phase.set_profile(1, profile_in_unit("TxProfile", 32.0, "A", 1))
  match one_phase.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => {
      assert_eq(schedule.charging_schedule_period[0].limit, 16.0)
      assert_eq(schedule.charging_schedule_period[0].number_phases, Some(1))
    }
    None => fail("expected a composite schedule")
  }
}

///|
test "tx profile only applies to its own transaction" {
  let cp = @station.ChargePoint::new("CP-36", @station.Version::V16)
  cp.set_profile(1, simple_profile("TxDefaultProfile", 20.0))
  let mut tx = simple_profile("TxProfile", 10.0)
  tx = { ..tx, transaction_id: Some(5), }
  cp.set_profile(1, tx)
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 20.0)
    None => fail("expected a composite schedule")
  }
  cp.begin_transaction(5)
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
}

///|
test "requested rate unit is honoured" {
  let cp = @station.ChargePoint::new("CP-37", @station.Version::V16)
  cp.set_profile(1, profile_in_unit("TxProfile", 10.0, "A", 3))
  match
    cp.composite_schedule_with_unit(1, "2026-11-07T05:00:00Z", 3600, Some("W")) {
    Some(schedule) => {
      assert_eq(schedule.charging_rate_unit, "W")
      assert_eq(schedule.charging_schedule_period[0].limit, 6900.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
test "timestamps with offsets are parsed" {
  let cp = @station.ChargePoint::new("CP-38", @station.Version::V16)
  cp.set_profile(1, simple_profile("TxDefaultProfile", 16.0))
  let mut high = simple_profile("TxProfile", 10.0)
  high = {
    ..high,
    stack_level: 1,
    valid_from: Some("2026-11-07T12:00:00+08:00"),
    valid_to: Some("2026-11-07T14:00:00+08:00"),
    charging_schedule: { ..high.charging_schedule, duration: Some(7200), },
  }
  cp.set_profile(1, high)
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 7200) {
    Some(schedule) => {
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
      assert_eq(schedule.charging_schedule_period[1].limit, 16.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
fn status_of(text : String) -> String {
  let frame = @wire.parse(text) catch { _ => return "no-result" }
  match frame {
    @wire.Frame::Result(result) =>
      @schema.get_string(result.payload, "status") catch {
        _ => "no-result"
      }
    _ => "no-result"
  }
}

///|
test "command connector ids are validated" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-39", @station.Version::V16),
    clock(),
  )
  let availability = @wire.encode(
    @wire.Frame::Call({
      id: "40",
      action: "ChangeAvailability",
      payload: @schema.obj([
        ("connectorId", @schema.integer(2)),
        ("type", @schema.text("Inoperative")),
      ]),
    }),
  )
  assert_eq(status_of(session.handle(availability)[0]), "Rejected")
  let unlock = @wire.encode(
    @wire.Frame::Call({
      id: "41",
      action: "UnlockConnector",
      payload: @schema.obj([("connectorId", @schema.integer(2))]),
    }),
  )
  assert_eq(status_of(session.handle(unlock)[0]), "NotSupported")
  let remote = @wire.encode(
    @wire.Frame::Call({
      id: "42",
      action: "RemoteStartTransaction",
      payload: @schema.obj([
        ("idTag", @schema.text("TAG-1")),
        ("connectorId", @schema.integer(2)),
      ]),
    }),
  )
  assert_eq(status_of(session.handle(remote)[0]), "Rejected")
}

///|
fn recurring_profile() -> @ocpp16.ChargingProfile {
  {
    charging_profile_id: 20,
    transaction_id: None,
    stack_level: 1,
    charging_profile_purpose: "TxDefaultProfile",
    charging_profile_kind: "Recurring",
    recurrency_kind: Some("Daily"),
    valid_from: None,
    valid_to: None,
    charging_schedule: {
      duration: Some(1800),
      start_schedule: Some("2026-11-07T05:00:00Z"),
      charging_rate_unit: "A",
      charging_schedule_period: [
        { start_period: 0, limit: 10.0, number_phases: Some(3), },
      ],
      min_charging_rate: None,
    },
  }
}

///|
test "recurring daily profile repeats after its duration" {
  let cp = @station.ChargePoint::new("CP-40", @station.Version::V16)
  cp.set_profile(1, simple_profile("TxDefaultProfile", 16.0))
  cp.set_profile(1, recurring_profile())
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 60) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
  match cp.composite_schedule(1, "2026-11-07T05:30:00Z", 60) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 16.0)
    None => fail("expected a composite schedule")
  }
  match cp.composite_schedule(1, "2026-11-08T05:00:00Z", 60) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
}

///|
test "weekly recurring profile repeats after seven days" {
  let weekly = { ..recurring_profile(), recurrency_kind: Some("Weekly"), }
  let cp = @station.ChargePoint::new("CP-49", @station.Version::V16)
  cp.set_profile(1, simple_profile("TxDefaultProfile", 16.0))
  cp.set_profile(1, weekly)
  match cp.composite_schedule(1, "2026-11-07T05:10:00Z", 60) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
  match cp.composite_schedule(1, "2026-11-07T05:30:00Z", 60) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 16.0)
    None => fail("expected a composite schedule")
  }
  // 604800 seconds later the same window comes back; 06:00 stays outside it.
  match cp.composite_schedule(1, "2026-11-14T05:10:00Z", 60) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
  match cp.composite_schedule(1, "2026-11-14T05:30:00Z", 60) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 16.0)
    None => fail("expected a composite schedule")
  }
}

///|
test "remote stop must name the current transaction" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-41", @station.Version::V16),
    clock(),
  )
  session.cp.begin_transaction(5)
  let wrong = @wire.encode(
    @wire.Frame::Call({
      id: "50",
      action: "RemoteStopTransaction",
      payload: @schema.obj([("transactionId", @schema.integer(6))]),
    }),
  )
  assert_eq(status_of(session.handle(wrong)[0]), "Rejected")
  let right = @wire.encode(
    @wire.Frame::Call({
      id: "51",
      action: "RemoteStopTransaction",
      payload: @schema.obj([("transactionId", @schema.integer(5))]),
    }),
  )
  assert_eq(status_of(session.handle(right)[0]), "Accepted")
}

///|
test "readonly configuration key is refused" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-42", @station.Version::V16),
    clock(),
  )
  let change = @wire.encode(
    @wire.Frame::Call({
      id: "52",
      action: "ChangeConfiguration",
      payload: @schema.obj([
        ("key", @schema.text("WebSocketPingInterval")),
        ("value", @schema.text("30")),
      ]),
    }),
  )
  let replies = session.handle(change)
  let frame = @wire.parse(replies[0])
  match frame {
    @wire.Frame::Result(result) =>
      assert_eq(@schema.get_string(result.payload, "status"), "Rejected")
    _ => fail("expected a result")
  }
  assert_true(session.cp.is_readonly("WebSocketPingInterval"))
  let get = @wire.encode(
    @wire.Frame::Call({
      id: "53",
      action: "GetConfiguration",
      payload: @schema.obj([]),
    }),
  )
  let get_frame = @wire.parse(session.handle(get)[0])
  match get_frame {
    @wire.Frame::Result(result) => {
      let keys = @schema.get_array(result.payload, "configurationKey")
      let mut observed = false
      for item in keys {
        if @schema.get_string(item, "key") == "WebSocketPingInterval" {
          observed = @schema.get_bool(item, "readonly")
        }
      }
      assert_true(observed)
    }
    _ => fail("expected a result")
  }
}

///|
test "data transfer distinguishes unknown message ids" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-43", @station.Version::V16),
    clock(),
  )
  session.cp.register_vendor("com.example")
  let frame = @wire.encode(
    @wire.Frame::Call({
      id: "60",
      action: "DataTransfer",
      payload: @schema.obj([
        ("vendorId", @schema.text("com.example")),
        ("messageId", @schema.text("status")),
      ]),
    }),
  )
  assert_eq(status_of(session.handle(frame)[0]), "UnknownMessageId")
  session.cp.register_message("com.example", "status")
  assert_eq(status_of(session.handle(frame)[0]), "Accepted")
}

///|
test "min charging rate below the limit pauses charging" {
  let cp = @station.ChargePoint::new("CP-44", @station.Version::V16)
  cp.set_profile(0, simple_profile("ChargePointMaxProfile", 10.0))
  let mut low = simple_profile("TxDefaultProfile", 4.0)
  low = {
    ..low,
    charging_schedule: {
      ..low.charging_schedule,
      min_charging_rate: Some(6.0),
    },
  }
  cp.set_profile(1, low)
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => assert_eq(schedule.charging_schedule_period[0].limit, 0.0)
    None => fail("expected a composite schedule")
  }
}

///|
test "firmware retries and diagnostics fields are stored" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-45", @station.Version::V16),
    clock(),
  )
  let update = @wire.encode(
    @wire.Frame::Call({
      id: "70",
      action: "UpdateFirmware",
      payload: @schema.obj([
        ("location", @schema.text("https://example.com/fw.bin")),
        ("retrieveDate", @schema.text("2026-11-07T06:00:00Z")),
        ("retries", @schema.integer(3)),
        ("retryInterval", @schema.integer(30)),
      ]),
    }),
  )
  ignore(session.handle(update))
  assert_eq(session.cp.firmware_retries(), Some(3))
  let diagnostics = @wire.encode(
    @wire.Frame::Call({
      id: "71",
      action: "GetDiagnostics",
      payload: @schema.obj([
        ("location", @schema.text("ftp://logs.example/")),
        ("retries", @schema.integer(2)),
        ("retryInterval", @schema.integer(45)),
        ("startTime", @schema.text("2026-11-07T03:00:00Z")),
        ("stopTime", @schema.text("2026-11-07T04:00:00Z")),
      ]),
    }),
  )
  let replies = session.handle(diagnostics)
  assert_eq(session.cp.diagnostics_location(), Some("ftp://logs.example/"))
  assert_eq(session.cp.diagnostics_retries(), Some(2))
  assert_eq(session.cp.diagnostics_retry_interval(), Some(45))
  assert_eq(session.cp.diagnostics_start(), Some("2026-11-07T03:00:00Z"))
  assert_eq(session.cp.diagnostics_stop(), Some("2026-11-07T04:00:00Z"))
  assert_true(replies[0].contains("fileName"))
}

///|
test "diagnostics status notification carries the status" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-50", @station.Version::V16),
    clock(),
  )
  let text = session.diagnostics_status_frame("Uploaded")
  match @wire.parse(text) {
    @wire.Frame::Call(call) => {
      assert_eq(call.action, "DiagnosticsStatusNotification")
      assert_eq(@schema.get_string(call.payload, "status"), "Uploaded")
    }
    _ => fail("expected a CALL")
  }
  assert_eq(session.cp.diagnostics_status(), "Uploaded")
}

///|
test "stop transaction replays the meter values of the transaction" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-51", @station.Version::V16),
    clock(),
  )
  let start = session.start_frame("TAG-1")
  accept_start(session, start, 7)
  ignore(session.meter_frame(1200, 60))
  ignore(session.meter_frame(800, 60))
  let text = session.stop_frame("Local", 0)
  match @wire.parse(text) {
    @wire.Frame::Call(call) => {
      assert_eq(call.action, "StopTransaction")
      let stop = @ocpp16.StopTransaction::from_json(call.payload)
      assert_eq(stop.transaction_id, 7)
      assert_eq(stop.meter_stop, 2000)
      match stop.transaction_data {
        Some(values) => {
          assert_eq(values.length(), 2)
          assert_eq(
            values[0].sampled_value[0].measurand,
            Some("Energy.Active.Import.Register"),
          )
          assert_eq(values[0].sampled_value[0].unit, Some("kWh"))
          assert_eq(values[1].sampled_value[0].value, "2")
        }
        None => fail("expected transactionData in StopTransaction")
      }
    }
    _ => fail("expected a CALL")
  }
  // A new transaction starts with an empty sample list.
  let second_start = session.start_frame("TAG-2")
  accept_start(session, second_start, 8)
  let second = session.stop_frame("Local", 0)
  match @wire.parse(second) {
    @wire.Frame::Call(call) =>
      match @ocpp16.StopTransaction::from_json(call.payload) {
        { transaction_id: 8, transaction_data: None, .. } => ()
        _ => fail("a fresh transaction must not inherit old samples")
      }
    _ => fail("expected a CALL")
  }
}

///|
test "a profile that starts inside the window takes over at validFrom" {
  let cp = @station.ChargePoint::new("CP-52", @station.Version::V16)
  cp.set_profile(1, simple_profile("TxDefaultProfile", 16.0))
  let mut late = simple_profile("TxDefaultProfile", 10.0)
  late = { ..late, stack_level: 1, valid_from: Some("2026-11-07T05:30:00Z"), }
  cp.set_profile(1, late)
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => {
      assert_eq(schedule.charging_schedule_period.length(), 2)
      assert_eq(schedule.charging_schedule_period[0].limit, 16.0)
      assert_eq(schedule.charging_schedule_period[1].start_period, 1800)
      assert_eq(schedule.charging_schedule_period[1].limit, 10.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
test "a duration without startSchedule runs out inside the window" {
  let cp = @station.ChargePoint::new("CP-53", @station.Version::V16)
  cp.set_profile(1, simple_profile("TxDefaultProfile", 16.0))
  let mut short = simple_profile("TxDefaultProfile", 10.0)
  short = {
    ..short,
    stack_level: 1,
    charging_schedule: { ..short.charging_schedule, duration: Some(1800), },
  }
  cp.set_profile(1, short)
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => {
      assert_eq(schedule.charging_schedule_period.length(), 2)
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
      assert_eq(schedule.charging_schedule_period[1].start_period, 1800)
      assert_eq(schedule.charging_schedule_period[1].limit, 16.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
test "an expiring station cap is cut into the connector schedule" {
  let cp = @station.ChargePoint::new("CP-54", @station.Version::V16)
  let mut cap = simple_profile("ChargePointMaxProfile", 10.0)
  cap = {
    ..cap,
    charging_schedule: { ..cap.charging_schedule, duration: Some(1800), },
  }
  cp.set_profile(0, cap)
  cp.set_profile(1, simple_profile("TxProfile", 16.0))
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => {
      assert_eq(schedule.charging_schedule_period.length(), 2)
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
      assert_eq(schedule.charging_schedule_period[1].start_period, 1800)
      assert_eq(schedule.charging_schedule_period[1].limit, 16.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
/// A 16 A baseline valid for 14 days from 2026-11-07 00:00 UTC, long enough to
/// cover multi-day and multi-week query windows.
fn long_base() -> @ocpp16.ChargingProfile {
  let base = simple_profile("TxDefaultProfile", 16.0)
  {
    ..base,
    charging_schedule: {
      ..base.charging_schedule,
      duration: Some(1209600),
      start_schedule: Some("2026-11-07T00:00:00Z"),
    },
  }
}

///|
test "a recurring daily profile expands across every day of the window" {
  let cp = @station.ChargePoint::new("CP-60", @station.Version::V16)
  cp.set_profile(1, long_base())
  cp.set_profile(1, recurring_profile())
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 172800) {
    Some(schedule) => {
      let periods = schedule.charging_schedule_period
      assert_eq(periods.length(), 4)
      assert_eq(periods[0].start_period, 0)
      assert_eq(periods[0].limit, 10.0)
      assert_eq(periods[1].start_period, 1800)
      assert_eq(periods[1].limit, 16.0)
      assert_eq(periods[2].start_period, 86400)
      assert_eq(periods[2].limit, 10.0)
      assert_eq(periods[3].start_period, 88200)
      assert_eq(periods[3].limit, 16.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
test "a recurring weekly profile repeats after seven days inside one window" {
  let weekly = { ..recurring_profile(), recurrency_kind: Some("Weekly"), }
  let cp = @station.ChargePoint::new("CP-61", @station.Version::V16)
  cp.set_profile(1, long_base())
  cp.set_profile(1, weekly)
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 608400) {
    Some(schedule) => {
      let periods = schedule.charging_schedule_period
      assert_eq(periods.length(), 4)
      assert_eq(periods[0].start_period, 0)
      assert_eq(periods[0].limit, 10.0)
      assert_eq(periods[1].start_period, 1800)
      assert_eq(periods[1].limit, 16.0)
      assert_eq(periods[2].start_period, 604800)
      assert_eq(periods[2].limit, 10.0)
      assert_eq(periods[3].start_period, 606600)
      assert_eq(periods[3].limit, 16.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
/// Runs 04:00-06:00 and drops from 16 A to 8 A at 05:30 (startPeriod 5400).
fn late_drop_profile() -> @ocpp16.ChargingProfile {
  let base = simple_profile("TxDefaultProfile", 16.0)
  {
    ..base,
    charging_schedule: {
      ..base.charging_schedule,
      duration: Some(7200),
      start_schedule: Some("2026-11-07T04:00:00Z"),
      charging_schedule_period: [
        { start_period: 0, limit: 16.0, number_phases: Some(3), },
        { start_period: 5400, limit: 8.0, number_phases: Some(3), },
      ],
    },
  }
}

///|
test "a period boundary is mapped into the query window" {
  let cp = @station.ChargePoint::new("CP-62", @station.Version::V16)
  cp.set_profile(1, late_drop_profile())
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => {
      let periods = schedule.charging_schedule_period
      assert_eq(periods.length(), 2)
      assert_eq(periods[0].start_period, 0)
      assert_eq(periods[0].limit, 16.0)
      assert_eq(periods[1].start_period, 1800)
      assert_eq(periods[1].limit, 8.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
/// A schedule whose first period starts later than the schedule start: the
/// stretch before it has no limit and must fall back to the lower profile.
fn leading_gap_profile() -> @ocpp16.ChargingProfile {
  let base = simple_profile("TxDefaultProfile", 16.0)
  {
    ..base,
    stack_level: 1,
    charging_schedule: {
      ..base.charging_schedule,
      duration: Some(7200),
      start_schedule: Some("2026-11-07T05:00:00Z"),
      charging_schedule_period: [
        { start_period: 1800, limit: 5.0, number_phases: Some(3), },
      ],
    },
  }
}

///|
test "a gap before the first period falls back to the lower profile" {
  let cp = @station.ChargePoint::new("CP-GAP", @station.Version::V16)
  cp.set_profile(1, long_base())
  cp.set_profile(1, leading_gap_profile())
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 7200) {
    Some(schedule) => {
      let periods = schedule.charging_schedule_period
      assert_eq(periods.length(), 2)
      assert_eq(periods[0].start_period, 0)
      assert_eq(periods[0].limit, 16.0)
      assert_eq(periods[1].start_period, 1800)
      assert_eq(periods[1].limit, 5.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
/// A recurring daily schedule whose first period starts at 900 s: the 0–900 s
/// gap inside every cycle must fall back, not drop the period entirely.
fn recurring_leading_gap() -> @ocpp16.ChargingProfile {
  {
    charging_profile_id: 31,
    transaction_id: None,
    stack_level: 1,
    charging_profile_purpose: "TxDefaultProfile",
    charging_profile_kind: "Recurring",
    recurrency_kind: Some("Daily"),
    valid_from: None,
    valid_to: None,
    charging_schedule: {
      duration: Some(2700),
      start_schedule: Some("2026-11-07T05:00:00Z"),
      charging_rate_unit: "A",
      charging_schedule_period: [
        { start_period: 900, limit: 5.0, number_phases: Some(3), },
        { start_period: 1800, limit: 8.0, number_phases: Some(3), },
      ],
      min_charging_rate: None,
    },
  }
}

///|
test "a recurring schedule repeats a leading gap as a fallback every cycle" {
  let cp = @station.ChargePoint::new("CP-GAP-R", @station.Version::V16)
  cp.set_profile(1, long_base())
  cp.set_profile(1, recurring_leading_gap())
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 90000) {
    Some(schedule) => {
      let periods = schedule.charging_schedule_period
      // Cycle 1: 0–900 fallback, 900–1800 5A, 1800–2700 8A, 2700+ fallback.
      // Cycle 2 repeats from 86400: the 86400–87300 gap keeps the 16 A fallback.
      assert_eq(periods.length(), 7)
      assert_eq(periods[0].start_period, 0)
      assert_eq(periods[0].limit, 16.0)
      assert_eq(periods[1].start_period, 900)
      assert_eq(periods[1].limit, 5.0)
      assert_eq(periods[2].start_period, 1800)
      assert_eq(periods[2].limit, 8.0)
      assert_eq(periods[3].start_period, 2700)
      assert_eq(periods[3].limit, 16.0)
      assert_eq(periods[4].start_period, 87300)
      assert_eq(periods[4].limit, 5.0)
      assert_eq(periods[5].start_period, 88200)
      assert_eq(periods[5].limit, 8.0)
      assert_eq(periods[6].start_period, 89100)
      assert_eq(periods[6].limit, 16.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
test "a minimum rate declared on the station cap also pauses" {
  let cp = @station.ChargePoint::new("CP-63", @station.Version::V16)
  let cap_base = simple_profile("ChargePointMaxProfile", 10.0)
  let cap = {
    ..cap_base,
    charging_schedule: {
      ..cap_base.charging_schedule,
      min_charging_rate: Some(6.0),
    },
  }
  cp.set_profile(0, cap)
  cp.set_profile(1, simple_profile("TxDefaultProfile", 4.0))
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => assert_eq(schedule.charging_schedule_period[0].limit, 0.0)
    None => fail("expected a composite schedule")
  }
}

///|
test "only the periods below the minimum rate are paused" {
  let base = simple_profile("TxProfile", 16.0)
  let shaped = {
    ..base,
    charging_schedule: {
      ..base.charging_schedule,
      duration: Some(3600),
      start_schedule: Some("2026-11-07T05:00:00Z"),
      charging_schedule_period: [
        { start_period: 0, limit: 16.0, number_phases: Some(3), },
        { start_period: 1800, limit: 4.0, number_phases: Some(3), },
      ],
      min_charging_rate: Some(6.0),
    },
  }
  let cp = @station.ChargePoint::new("CP-64", @station.Version::V16)
  cp.set_profile(1, shaped)
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) => {
      let periods = schedule.charging_schedule_period
      assert_eq(periods.length(), 2)
      assert_eq(periods[0].start_period, 0)
      assert_eq(periods[0].limit, 16.0)
      assert_eq(periods[1].start_period, 1800)
      assert_eq(periods[1].limit, 0.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
test "a recurring daily profile repeats a paused period every cycle" {
  let base = recurring_profile()
  let pattern = {
    ..base,
    charging_schedule: {
      ..base.charging_schedule,
      charging_schedule_period: [
        { start_period: 0, limit: 10.0, number_phases: Some(3), },
        { start_period: 900, limit: 4.0, number_phases: Some(3), },
      ],
      min_charging_rate: Some(6.0),
    },
  }
  let cp = @station.ChargePoint::new("CP-65", @station.Version::V16)
  cp.set_profile(1, long_base())
  cp.set_profile(1, pattern)
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 90000) {
    Some(schedule) => {
      let periods = schedule.charging_schedule_period
      assert_eq(periods.length(), 6)
      assert_eq(periods[0].start_period, 0)
      assert_eq(periods[0].limit, 10.0)
      assert_eq(periods[1].start_period, 900)
      assert_eq(periods[1].limit, 0.0)
      assert_eq(periods[2].start_period, 1800)
      assert_eq(periods[2].limit, 16.0)
      assert_eq(periods[3].start_period, 86400)
      assert_eq(periods[3].limit, 10.0)
      assert_eq(periods[4].start_period, 87300)
      assert_eq(periods[4].limit, 0.0)
      assert_eq(periods[5].start_period, 88200)
      assert_eq(periods[5].limit, 16.0)
    }
    None => fail("expected a composite schedule")
  }
}

///|
fn local_list_version_of(text : String) -> Int32 {
  let frame = @wire.parse(text) catch { _ => return -1 }
  match frame {
    @wire.Frame::Result(result) => {
      let reply = @ocpp16.GetLocalListVersionResponse::from_json(result.payload) catch {
        _ => { list_version: -1, }
      }
      reply.list_version
    }
    _ => -1
  }
}

///|
test "GetLocalListVersion reports the stored version" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-54", @station.Version::V16),
    clock(),
  )
  let query = @wire.encode(
    @wire.Frame::Call({
      id: "q1",
      action: "GetLocalListVersion",
      payload: @schema.obj([]),
    }),
  )
  // Before any update the stored version is zero.
  let replies = session.handle(query)
  assert_eq(replies.length(), 1)
  assert_eq(local_list_version_of(replies[0]), 0)
  // A full update moves the version reported by the session.
  ignore(session.handle(local_list_call("q2", 3)))
  assert_eq(local_list_version_of(session.handle(query)[0]), 3)
  // A refused differential update leaves the reported version unchanged.
  ignore(
    session.handle(
      list_frame("q3", 3, "Differential", [
        @schema.obj([
          ("idTag", @schema.text("TAG-3")),
          ("idTagInfo", @schema.obj([("status", @schema.text("Accepted"))])),
        ]),
      ]),
    ),
  )
  assert_eq(local_list_version_of(session.handle(query)[0]), 3)
}

///|
test "set voltage drives the watt to ampere conversion" {
  let default_station = @station.ChargePoint::new(
    "CP-56",
    @station.Version::V16,
  )
  default_station.set_profile(
    0,
    profile_in_unit("ChargePointMaxProfile", 2300.0, "W", 1),
  )
  default_station.set_profile(1, profile_in_unit("TxProfile", 16.0, "A", 1))
  // The default voltage is 230 V, so 2300 W is a 10 A ceiling.
  match default_station.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
  let custom_station = @station.ChargePoint::new("CP-57", @station.Version::V16)
  custom_station.set_voltage(400.0)
  custom_station.set_profile(
    0,
    profile_in_unit("ChargePointMaxProfile", 4000.0, "W", 1),
  )
  custom_station.set_profile(1, profile_in_unit("TxProfile", 16.0, "A", 1))
  // At 400 V, 4000 W is 10 A; at the default 230 V it would be 17.39 A and
  // the transaction profile would cap it at 16 A instead.
  match custom_station.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
}

///|
test "UnlockConnector unlocks the legal connectors" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-55", @station.Version::V16),
    clock(),
  )
  let start = session.start_frame("TAG-1")
  accept_start(session, start, 7)
  assert_true(session.cp.is_charging())
  let unlock_one = @wire.encode(
    @wire.Frame::Call({
      id: "43",
      action: "UnlockConnector",
      payload: @schema.obj([("connectorId", @schema.integer(1))]),
    }),
  )
  assert_eq(status_of(session.handle(unlock_one)[0]), "Unlocked")
  assert_eq(session.cp.connector, @schema.ConnectorStatus::Available)
  assert_true(session.cp.transaction_16 is None)
  // Connector 0 targets the charge point as a whole and is accepted as well.
  session.cp.connector = @schema.ConnectorStatus::Faulted
  let unlock_zero = @wire.encode(
    @wire.Frame::Call({
      id: "44",
      action: "UnlockConnector",
      payload: @schema.obj([("connectorId", @schema.integer(0))]),
    }),
  )
  assert_eq(status_of(session.handle(unlock_zero)[0]), "Unlocked")
  assert_eq(session.cp.connector, @schema.ConnectorStatus::Available)
}

///|
test "update firmware keeps the retry interval" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-58", @station.Version::V16),
    clock(),
  )
  let update = @wire.encode(
    @wire.Frame::Call({
      id: "90",
      action: "UpdateFirmware",
      payload: @schema.obj([
        ("location", @schema.text("https://example.com/fw.bin")),
        ("retrieveDate", @schema.text("2026-11-07T06:00:00Z")),
        ("retries", @schema.integer(3)),
        ("retryInterval", @schema.integer(30)),
      ]),
    }),
  )
  ignore(session.handle(update))
  assert_eq(
    session.cp.firmware(),
    Some(("https://example.com/fw.bin", "2026-11-07T06:00:00Z")),
  )
  assert_eq(session.cp.firmware_retries(), Some(3))
  assert_eq(session.cp.firmware_retry_interval, Some(30))
}

///|
test "composite schedule response uses the standard chargingSchedule field" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-59", @station.Version::V16),
    clock(),
  )
  session.cp.set_profile(1, simple_profile("TxDefaultProfile", 16.0))
  let get = @wire.encode(
    @wire.Frame::Call({
      id: "91",
      action: "GetCompositeSchedule",
      payload: @schema.obj([
        ("connectorId", @schema.integer(1)),
        ("duration", @schema.integer(3600)),
      ]),
    }),
  )
  let replies = session.handle(get)
  assert_eq(replies.length(), 1)
  assert_true(replies[0].contains("\"chargingSchedule\""))
  assert_true(!replies[0].contains("\"schedule\""))
  match @wire.parse(replies[0]) {
    @wire.Frame::Result(result) => {
      let payload = @ocpp16.GetCompositeScheduleResponse::from_json(
        result.payload,
      ) catch {
        _ => fail("expected a standard GetCompositeSchedule response")
      }
      assert_eq(payload.status, "Accepted")
      assert_true(payload.charging_schedule is Some(_))
    }
    _ => fail("expected a CALLRESULT")
  }
}

///|
test "backend transaction id drives metering and remote stop" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-60", @station.Version::V16),
    clock(),
  )
  let start = session.start_frame("TAG-1")
  accept_start(session, start, 42)
  assert_eq(session.cp.transaction_16, Some(42))
  let meter = session.meter_frame(500, 60)
  match @wire.parse(meter) {
    @wire.Frame::Call(call) => {
      assert_eq(call.action, "MeterValues")
      let payload = @ocpp16.MeterValues::from_json(call.payload) catch {
        _ => fail("expected MeterValues payload")
      }
      assert_eq(payload.transaction_id, Some(42))
    }
    _ => fail("expected a MeterValues call")
  }
  let wrong = @wire.encode(
    @wire.Frame::Call({
      id: "r1",
      action: "RemoteStopTransaction",
      payload: @schema.obj([("transactionId", @schema.integer(41))]),
    }),
  )
  assert_eq(status_of(session.handle(wrong)[0]), "Rejected")
  let right = @wire.encode(
    @wire.Frame::Call({
      id: "r2",
      action: "RemoteStopTransaction",
      payload: @schema.obj([("transactionId", @schema.integer(42))]),
    }),
  )
  assert_eq(status_of(session.handle(right)[0]), "Accepted")
  let stop = session.stop_frame("Remote", 0)
  match @wire.parse(stop) {
    @wire.Frame::Call(call) => {
      let payload = @ocpp16.StopTransaction::from_json(call.payload)
      assert_eq(payload.transaction_id, 42)
    }
    _ => fail("expected a StopTransaction call")
  }
}

///|
test "only a matching accepted start result opens the transaction" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-61", @station.Version::V16),
    clock(),
  )
  let start = session.start_frame("TAG-1")
  let call_id = match @wire.parse(start) {
    @wire.Frame::Call(call) => call.id
    _ => fail("expected a StartTransaction call")
  }
  // A result with another call id must be ignored.
  let other_payload : @ocpp16.StartTransactionResponse = {
    transaction_id: 77,
    id_tag_info: {
      status: @schema.AuthorizationStatus::Accepted,
      expiry_date: None,
      parent_id_tag: None,
    },
  }
  let other = @wire.encode(
    @wire.Frame::Result({
      id: "not-the-start",
      payload: other_payload.to_json(),
    }),
  )
  ignore(session.handle(other))
  assert_true(session.cp.transaction_16 is None)
  assert_true(!session.cp.is_charging())
  // A matching result with a refused tag must not open it either.
  let refused_payload : @ocpp16.StartTransactionResponse = {
    transaction_id: 78,
    id_tag_info: {
      status: @schema.AuthorizationStatus::Blocked,
      expiry_date: None,
      parent_id_tag: None,
    },
  }
  let refused = @wire.encode(
    @wire.Frame::Result({ id: call_id, payload: refused_payload.to_json(), }),
  )
  ignore(session.handle(refused))
  assert_true(session.cp.transaction_16 is None)
  assert_true(!session.cp.is_charging())
  assert_eq(session.cp.connector, @schema.ConnectorStatus::Available)
}

///|
test "remote start is rejected while a transaction is live" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-62", @station.Version::V16),
    clock(),
  )
  let start = session.start_frame("TAG-1")
  accept_start(session, start, 6)
  let command = @wire.encode(
    @wire.Frame::Call({
      id: "cs-3",
      action: "RemoteStartTransaction",
      payload: @schema.obj([("idTag", @schema.text("TAG-2"))]),
    }),
  )
  let replies = session.handle(command)
  assert_eq(replies.length(), 1)
  assert_eq(status_of(replies[0]), "Rejected")
  assert_eq(session.cp.transaction_16, Some(6))
  assert_eq(session.cp.transaction_label(), "6")
}

///|
test "a late accepted start result does not reopen a reset charge point" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-63", @station.Version::V16),
    clock(),
  )
  let start = session.start_frame("TAG-1")
  let call_id = match @wire.parse(start) {
    @wire.Frame::Call(call) => call.id
    _ => fail("expected a StartTransaction call")
  }
  // The central system resets the charge point before answering the start.
  let reset = @wire.encode(
    @wire.Frame::Call({
      id: "rs-1",
      action: "Reset",
      payload: @schema.obj([("type", @schema.text("Soft"))]),
    }),
  )
  ignore(session.handle(reset))
  assert_eq(session.cp.connector, @schema.ConnectorStatus::Available)
  assert_true(session.cp.transaction_16 is None)
  // A late Accepted result must not drag the reset point back to Charging.
  let late_payload : @ocpp16.StartTransactionResponse = {
    transaction_id: 99,
    id_tag_info: {
      status: @schema.AuthorizationStatus::Accepted,
      expiry_date: None,
      parent_id_tag: None,
    },
  }
  let late = @wire.encode(
    @wire.Frame::Result({ id: call_id, payload: late_payload.to_json(), }),
  )
  ignore(session.handle(late))
  assert_true(session.cp.transaction_16 is None)
  assert_eq(session.cp.connector, @schema.ConnectorStatus::Available)
  assert_true(!session.cp.is_charging())
}

///|
test "a charge point cap update with the same id replaces the old limit" {
  let cp = @station.ChargePoint::new("CP-64", @station.Version::V16)
  cp.set_profile(0, named_profile(7, "ChargePointMaxProfile", 16.0))
  // The central lowers the whole-station cap from 16 A to 10 A, same purpose,
  // same stack level, same chargingProfileId.
  cp.set_profile(0, named_profile(7, "ChargePointMaxProfile", 10.0))
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
}

///|
test "a charge point cap update with a new id still supersedes" {
  let cp = @station.ChargePoint::new("CP-65", @station.Version::V16)
  cp.set_profile(0, named_profile(7, "ChargePointMaxProfile", 16.0))
  // A fresh id carrying the same purpose and stack level must take over even
  // though the id differs from the previous cap.
  cp.set_profile(0, named_profile(8, "ChargePointMaxProfile", 10.0))
  match cp.composite_schedule(1, "2026-11-07T05:00:00Z", 3600) {
    Some(schedule) =>
      assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
    None => fail("expected a composite schedule")
  }
}

///|
/// Encode a whole-station SetChargingProfile (connectorId 0) with one period.
fn cap_profile_call(id : String, profile_id : Int32, limit : Double) -> String {
  @wire.encode(
    @wire.Frame::Call({
      id,
      action: "SetChargingProfile",
      payload: @schema.obj([
        ("connectorId", @schema.integer(0)),
        (
          "csChargingProfiles",
          @schema.obj([
            ("chargingProfileId", @schema.integer(profile_id)),
            ("stackLevel", @schema.integer(0)),
            ("chargingProfilePurpose", @schema.text("ChargePointMaxProfile")),
            ("chargingProfileKind", @schema.text("Absolute")),
            (
              "chargingSchedule",
              @schema.obj([
                ("chargingRateUnit", @schema.text("A")),
                (
                  "chargingSchedulePeriod",
                  Json::array([
                    @schema.obj([
                      ("startPeriod", @schema.integer(0)),
                      ("limit", @schema.number(limit)),
                    ]),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ]),
    }),
  )
}

///|
test "a whole-station cap update takes effect over SetChargingProfile" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-66", @station.Version::V16),
    clock(),
  )
  ignore(session.handle(cap_profile_call("s1", 1, 16.0)))
  // The central lowers the whole-station cap 16 A -> 10 A, same purpose and
  // stack level (only the id changes, as the spec permits).
  ignore(session.handle(cap_profile_call("s2", 2, 10.0)))
  let get = @wire.encode(
    @wire.Frame::Call({
      id: "g1",
      action: "GetCompositeSchedule",
      payload: @schema.obj([
        ("connectorId", @schema.integer(1)),
        ("duration", @schema.integer(3600)),
      ]),
    }),
  )
  let replies = session.handle(get)
  assert_eq(replies.length(), 1)
  match @wire.parse(replies[0]) {
    @wire.Frame::Result(result) => {
      let payload = @ocpp16.GetCompositeScheduleResponse::from_json(
        result.payload,
      ) catch {
        _ => fail("expected a GetCompositeSchedule response")
      }
      assert_eq(payload.status, "Accepted")
      match payload.charging_schedule {
        Some(schedule) =>
          assert_eq(schedule.charging_schedule_period[0].limit, 10.0)
        None => fail("expected a chargingSchedule")
      }
    }
    _ => fail("expected a CALLRESULT")
  }
}

///|
fn local_auth_call(
  id : String,
  version : Int32,
  update_type : String,
  entries : Array[Json],
) -> String {
  @wire.encode(
    @wire.Frame::Call({
      id,
      action: "SendLocalList",
      payload: @schema.obj([
        ("listVersion", @schema.integer(version)),
        ("updateType", @schema.text(update_type)),
        ("localAuthorizationList", Json::array(entries)),
      ]),
    }),
  )
}

///|
fn auth_entry(tag : String, status : String, expiry : String?) -> Json {
  let info = match expiry {
    Some(value) =>
      [("status", @schema.text(status)), ("expiryDate", @schema.text(value))]
    None => [("status", @schema.text(status))]
  }
  @schema.obj([("idTag", @schema.text(tag)), ("idTagInfo", @schema.obj(info))])
}

///|
test "a credential's authorization status is kept, not collapsed to a bare tag" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-LA-1", @station.Version::V16),
    clock(),
  )
  // Full list: TAG-OK accepted with an expiry, TAG-BAD blocked.
  ignore(
    session.handle(
      local_auth_call("a1", 1, "Full", [
        auth_entry("TAG-OK", "Accepted", Some("2026-12-31T23:59:59Z")),
        auth_entry("TAG-BAD", "Blocked", None),
      ]),
    ),
  )
  match session.cp.authorization_for("TAG-OK") {
    Some(info) => {
      assert_eq(info.status, @schema.AuthorizationStatus::Accepted)
      assert_eq(info.expiry_date, Some("2026-12-31T23:59:59Z"))
    }
    None => fail("expected TAG-OK to be stored with its status")
  }
  match session.cp.authorization_for("TAG-BAD") {
    Some(info) => assert_eq(info.status, @schema.AuthorizationStatus::Blocked)
    None => fail("expected TAG-BAD to be stored with its status")
  }
  assert_true(session.cp.authorization_for("TAG-MISSING") is None)
}

///|
test "flipping an accepted credential to Blocked takes effect in place" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-LA-2", @station.Version::V16),
    clock(),
  )
  // TAG-X is accepted.
  ignore(
    session.handle(
      local_auth_call("b1", 1, "Full", [auth_entry("TAG-X", "Accepted", None)]),
    ),
  )
  match session.cp.authorization_for("TAG-X") {
    Some(info) => assert_eq(info.status, @schema.AuthorizationStatus::Accepted)
    None => fail("expected TAG-X accepted")
  }
  // The central re-presents TAG-X as Blocked (same tag, new version).
  ignore(
    session.handle(
      local_auth_call("b2", 2, "Differential", [
        auth_entry("TAG-X", "Blocked", None),
      ]),
    ),
  )
  assert_eq(session.cp.local_list.length(), 1)
  match session.cp.authorization_for("TAG-X") {
    Some(info) => assert_eq(info.status, @schema.AuthorizationStatus::Blocked)
    None => fail("expected TAG-X blocked after the update")
  }
}

///|
test "a differential entry without idTagInfo removes the credential" {
  let session = @station.Session::new(
    @station.ChargePoint::new("CP-LA-3", @station.Version::V16),
    clock(),
  )
  ignore(
    session.handle(
      local_auth_call("c1", 1, "Full", [auth_entry("TAG-Y", "Accepted", None)]),
    ),
  )
  ignore(
    session.handle(
      local_auth_call("c2", 2, "Differential", [
        @schema.obj([("idTag", @schema.text("TAG-Y"))]),
      ]),
    ),
  )
  assert_eq(session.cp.local_list.length(), 0)
  assert_true(session.cp.authorization_for("TAG-Y") is None)
}
