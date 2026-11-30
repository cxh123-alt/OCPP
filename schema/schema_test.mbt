// Schema tests pin the small conventions that both protocol versions depend
// on: optional keys, fixed-width timestamps and the exact status strings.

///|
test "object round trip with optional keys" {
  let payload = @schema.obj([
    ("model", @schema.text("AC-7")),
    ("vendor", @schema.text("MoonCharge")),
  ])
  assert_eq(@schema.get_string(payload, "model"), "AC-7")
  assert_eq(@schema.opt_string(payload, "serialNumber"), None)
  assert_eq(@schema.opt_string(payload, "vendor"), Some("MoonCharge"))
}

///|
test "wrong field type is named" {
  let payload = @schema.obj([("connectorId", @schema.text("one"))])
  let caught = try {
    ignore(@schema.get_int(payload, "connectorId"))
    false
  } catch {
    @schema.SchemaError::WrongType(key) => key == "connectorId"
    _ => false
  }
  assert_true(caught)
}

///|
test "missing field is named" {
  let payload = @schema.obj([])
  let caught = try {
    ignore(@schema.get_string(payload, "idTag"))
    false
  } catch {
    @schema.SchemaError::MissingField(key) => key == "idTag"
    _ => false
  }
  assert_true(caught)
}

///|
test "timestamp is zero padded" {
  let time : @schema.ClockTime = {
    year: 2026,
    month: 11,
    day: 7,
    hour: 5,
    minute: 0,
    second: 9,
  }
  assert_eq(time.iso(), "2026-11-07T05:00:09Z")
}

///|
test "advancing a clock wraps within the day" {
  let time : @schema.ClockTime = {
    year: 2026,
    month: 11,
    day: 7,
    hour: 23,
    minute: 59,
    second: 50,
  }
  assert_eq(time.advance(20).iso(), "2026-11-07T00:00:10Z")
}

///|
test "status codes survive a trip through text" {
  assert_eq(
    @schema.registration_status("Pending"),
    Some(@schema.RegistrationStatus::Pending),
  )
  assert_eq(@schema.RegistrationStatus::Pending.code(), "Pending")
  assert_eq(
    @schema.connector_status("SuspendedEVSE"),
    Some(@schema.ConnectorStatus::SuspendedEVSE),
  )
  assert_eq(@schema.ConnectorStatus::SuspendedEVSE.code(), "SuspendedEVSE")
  assert_eq(@schema.reset_kind("Hard"), Some(@schema.ResetKind::Hard))
  assert_eq(@schema.registration_status("Maybe"), None)
}
