// The charge point's own state: which connector is doing what and how much
// energy has gone through it. Frames are built on top of this, never the other
// way round.

///|
#derive(Debug, Eq)
pub(all) enum Version {
  V16
}

///|
pub fn Version::label(self : Version) -> String {
  match self {
    V16 => "1.6J"
  }
}

///|
#derive(Debug, Eq)
pub(all) struct ChargePoint {
  id : String
  vendor : String
  model : String
  version : Version
  mut serial : Int32
  mut connector : @schema.ConnectorStatus
  mut transaction_16 : Int32?
  mut meter_wh : Int32
  mut meter_samples : Array[@ocpp16.MeterValue]
  mut local_list_version : Int32
  mut local_list : Array[@ocpp16.AuthorizationData]
  mut voltage : Double
  mut reservations : Array[(Int32, String, Int32)]
  mut profiles : Array[(Int32, @ocpp16.ChargingProfile)]
  mut config : Array[(String, String)]
  readonly_keys : Array[String]
  mut auth_cache : Array[String]
  mut firmware : (String, String)?
  mut firmware_retries : Int32?
  mut firmware_retry_interval : Int32?
  mut diagnostics_location : String?
  mut diagnostics_retries : Int32?
  mut diagnostics_retry_interval : Int32?
  mut diagnostics_start : String?
  mut diagnostics_stop : String?
  mut firmware_status : String
  mut diagnostics_status : String
  mut vendors : Array[String]
  mut message_routes : Array[(String, String)]
  mut last_trigger : String?
  mut booted : Bool
}

///|
pub fn ChargePoint::new(id : String, version : Version) -> ChargePoint {
  {
    id,
    vendor: "MoonCharge",
    model: "MC-7",
    version,
    serial: 0,
    connector: @schema.ConnectorStatus::Available,
    transaction_16: None,
    meter_wh: 0,
    meter_samples: [],
    local_list_version: 0,
    local_list: [],
    voltage: 230.0,
    reservations: [],
    profiles: [],
    readonly_keys: ["WebSocketPingInterval"],
    config: [
      ("WebSocketPingInterval", "60"),
      ("MeterValueSampleInterval", "300"),
    ],
    auth_cache: [],
    firmware: None,
    firmware_retries: None,
    firmware_retry_interval: None,
    diagnostics_location: None,
    diagnostics_retries: None,
    diagnostics_retry_interval: None,
    diagnostics_start: None,
    diagnostics_stop: None,
    firmware_status: "Idle",
    diagnostics_status: "Idle",
    vendors: [],
    message_routes: [],
    last_trigger: None,
    booted: false,
  }
}

///|
fn ChargePoint::next_serial(self : ChargePoint) -> Int32 {
  self.serial = self.serial + 1
  self.serial
}

///|
fn ChargePoint::message_id(self : ChargePoint) -> String {
  ignore(self.next_serial())
  self.id + "-" + self.serial.to_string()
}

///|
pub fn ChargePoint::is_charging(self : ChargePoint) -> Bool {
  self.connector == @schema.ConnectorStatus::Charging
}

///|
pub fn ChargePoint::transaction_label(self : ChargePoint) -> String {
  match self.transaction_16 {
    Some(value) => value.to_string()
    None => "-"
  }
}

///|
pub fn ChargePoint::begin_transaction(self : ChargePoint, id : Int32) -> Unit {
  self.transaction_16 = Some(id)
  self.connector = @schema.ConnectorStatus::Charging
  // Samples belong to one transaction: StopTransaction only reports what
  // happened between StartTransaction and StopTransaction.
  self.meter_samples = []
}

///|
pub fn ChargePoint::end_transaction(self : ChargePoint) -> Unit {
  self.connector = @schema.ConnectorStatus::Finishing
}

///|
pub fn ChargePoint::add_energy(self : ChargePoint, wh : Int32) -> Unit {
  self.meter_wh = self.meter_wh + wh
}

///|
/// Keep one MeterValues entry for the running transaction so StopTransaction
/// can replay it as `transactionData`.
pub fn ChargePoint::record_meter_value(
  self : ChargePoint,
  value : @ocpp16.MeterValue,
) -> Unit {
  self.meter_samples.push(value)
}

///|
pub fn ChargePoint::transaction_data(
  self : ChargePoint,
) -> Array[@ocpp16.MeterValue] {
  self.meter_samples
}

///|
/// Apply a local list update. `Full` replaces the list, `Differential` upserts
/// or removes entries, and a differential version that is not newer than the
/// stored one is refused with VersionMismatch.
///
/// Each entry keeps its full `IdTagInfo` (authorization status and expiry), not
/// just the tag string, so a host can authorise a presented idTag against the
/// stored status and validity — the "真实鉴权" semantics the proposal lists for
/// the Local Auth List feature. A differential update that re-presents a tag
/// (for example flipping an accepted credential to Blocked, or extending its
/// expiryDate) replaces the stored entry in place rather than appending a
/// duplicate or silently dropping the new status.
pub fn ChargePoint::apply_local_list(
  self : ChargePoint,
  version : Int32,
  entries : Array[@ocpp16.AuthorizationData],
  update_type : String,
) -> String {
  if update_type != "Full" && update_type != "Differential" {
    return "NotSupported"
  }
  if update_type == "Differential" && version <= self.local_list_version {
    return "VersionMismatch"
  }
  if update_type == "Full" {
    let next : Array[@ocpp16.AuthorizationData] = []
    for entry in entries {
      next.push(entry)
    }
    self.local_list = next
  } else {
    for entry in entries {
      let without_id_tag_info = entry.id_tag_info is None
      let mut index : Int32? = None
      for i = 0; i < self.local_list.length(); i = i + 1 {
        if self.local_list[i].id_tag == entry.id_tag {
          index = Some(i)
        }
      }
      match index {
        Some(i) =>
          if without_id_tag_info {
            // An entry with no idTagInfo removes the credential.
            ignore(self.local_list.remove(i))
          } else {
            // Re-presented tag: replace the stored status/expiry in place.
            self.local_list[i] = entry
          }
        None => if !without_id_tag_info { self.local_list.push(entry) }
      }
    }
  }
  self.local_list_version = version
  "Accepted"
}

///|
/// Look up the stored authorization entry for an idTag, so a host can decide
/// whether to allow a charge: `None` means the tag is not on the local list,
/// `Some(IdTagInfo)` carries its `status` (`Accepted`/`Blocked`/`Expired`/...)
/// and `expiryDate`. A credential that was later set to `Blocked` therefore
/// resolves to `Blocked`, not to a bare tag.
pub fn ChargePoint::authorization_for(
  self : ChargePoint,
  id_tag : String,
) -> @ocpp16.IdTagInfo? {
  for entry in self.local_list {
    if entry.id_tag == id_tag {
      return entry.id_tag_info
    }
  }
  None
}

///|
pub fn ChargePoint::set_voltage(self : ChargePoint, voltage : Double) -> Unit {
  self.voltage = voltage
}

///|
pub fn ChargePoint::local_list_version(self : ChargePoint) -> Int32 {
  self.local_list_version
}

///|
/// Reserve a connector. A connector that is charging or already reserved
/// reports Occupied instead of accepting a second reservation.
pub fn ChargePoint::reserve(
  self : ChargePoint,
  id : Int32,
  expiry : String,
  connector_id : Int32,
) -> String {
  match self.connector {
    @schema.ConnectorStatus::Available => ()
    @schema.ConnectorStatus::Unavailable => return "Unavailable"
    @schema.ConnectorStatus::Faulted => return "Faulted"
    _ => return "Occupied"
  }
  for item in self.reservations {
    if item.2 == connector_id {
      return "Occupied"
    }
  }
  self.reservations.push((id, expiry, connector_id))
  "Accepted"
}

///|
pub fn ChargePoint::cancel_reservation(self : ChargePoint, id : Int32) -> Bool {
  let kept : Array[(Int32, String, Int32)] = []
  let mut found = false
  for item in self.reservations {
    if item.0 == id {
      found = true
    } else {
      kept.push(item)
    }
  }
  self.reservations = kept
  found
}

///|
pub fn ChargePoint::reservation_count(self : ChargePoint) -> Int32 {
  self.reservations.length()
}

///|
/// Release reservations whose expiry is in the past. Hosts can call this on a
/// timer; ReserveNow also calls it before accepting a new reservation.
pub fn ChargePoint::release_expired(self : ChargePoint, now : String) -> Int32 {
  // Compare instants, not their written form: "13:00+08:00" is earlier than
  // "06:00Z" even though it sorts later as a string. Unparseable values are
  // kept so bad input can never silently drop a live reservation.
  let now_epoch = parse_iso(now)
  let kept : Array[(Int32, String, Int32)] = []
  let mut removed = 0
  for item in self.reservations {
    let expired = match (parse_iso(item.1), now_epoch) {
      (Some(expiry_epoch), Some(current_epoch)) => expiry_epoch <= current_epoch
      _ => false
    }
    if expired {
      removed = removed + 1
    } else {
      kept.push(item)
    }
  }
  self.reservations = kept
  removed
}

///|
pub fn ChargePoint::set_profile(
  self : ChargePoint,
  connector_id : Int32,
  profile : @ocpp16.ChargingProfile,
) -> Unit {
  // A charge point keeps one profile per (connector, purpose, stack level):
  // setting a new profile with the same key replaces the old one in place. This
  // is what makes a whole-station cap update (same purpose, same level, 16 A ->
  // 10 A) take effect instead of leaving the stale limit behind to win.
  let mut replaced = false
  let mut i = 0
  while i < self.profiles.length() {
    let item = self.profiles[i]
    if item.0 == connector_id &&
      item.1.charging_profile_purpose == profile.charging_profile_purpose &&
      item.1.stack_level == profile.stack_level {
      self.profiles[i] = (connector_id, profile)
      replaced = true
      break
    }
    i = i + 1
  }
  if !replaced {
    self.profiles.push((connector_id, profile))
  }
}

///|
/// Remove profiles matching the optional filters. A None filter matches every
/// profile; the return value is the number removed.
pub fn ChargePoint::clear_profiles(
  self : ChargePoint,
  id : Int32?,
  connector_id : Int32?,
  purpose : String?,
  stack_level : Int32?,
) -> Int32 {
  let kept : Array[(Int32, @ocpp16.ChargingProfile)] = []
  let mut removed = 0
  for item in self.profiles {
    let profile = item.1
    let mut matches = true
    match id {
      Some(value) => if profile.charging_profile_id != value { matches = false }
      None => ()
    }
    match connector_id {
      Some(value) => if item.0 != value { matches = false }
      None => ()
    }
    match purpose {
      Some(value) =>
        if profile.charging_profile_purpose != value {
          matches = false
        }
      None => ()
    }
    match stack_level {
      Some(value) => if profile.stack_level != value { matches = false }
      None => ()
    }
    if matches {
      removed = removed + 1
    } else {
      kept.push(item)
    }
  }
  self.profiles = kept
  removed
}

///|
/// Epoch at which a schedule begins: startSchedule when present, otherwise
/// validFrom, otherwise the query origin (mirrors schedule_offset).
fn schedule_start_epoch(
  profile : @ocpp16.ChargingProfile,
  now_epoch : Int32,
) -> Int32 {
  let explicit = match profile.charging_schedule.start_schedule {
    Some(value) => parse_iso(value)
    None => None
  }
  match explicit {
    Some(epoch) => epoch
    None =>
      match profile.valid_from {
        Some(value) =>
          match parse_iso(value) {
            Some(epoch) => epoch
            None => now_epoch
          }
        None => now_epoch
      }
  }
}

///|
/// Cycle length when a Recurring profile anchors on a parsed startSchedule.
fn recurrence_span(profile : @ocpp16.ChargingProfile) -> Int32? {
  match profile.charging_schedule.start_schedule {
    Some(value) =>
      match parse_iso(value) {
        Some(_) =>
          if profile.charging_profile_kind == "Recurring" {
            match profile.recurrency_kind {
              Some("Weekly") => Some(604800)
              _ => Some(86400)
            }
          } else {
            None
          }
        None => None
      }
    None => None
  }
}

///|
fn push_offset(
  at : Int32,
  now_epoch : Int32,
  horizon : Int32,
  points : Array[Int32],
) -> Unit {
  if at > now_epoch && at < horizon {
    points.push(at - now_epoch)
  }
}

///|
/// Add every instant at which a profile can change the composite output:
/// validity bounds, schedule start, duration end, period starts, and for a
/// Recurring profile the same points in every cycle that overlaps the window.
fn collect_profile_boundaries(
  profile : @ocpp16.ChargingProfile,
  now_epoch : Int32,
  horizon : Int32,
  points : Array[Int32],
) -> Unit {
  match profile.valid_from {
    Some(value) =>
      match parse_iso(value) {
        Some(epoch) => push_offset(epoch, now_epoch, horizon, points)
        None => ()
      }
    None => ()
  }
  match profile.valid_to {
    Some(value) =>
      match parse_iso(value) {
        Some(epoch) => push_offset(epoch, now_epoch, horizon, points)
        None => ()
      }
    None => ()
  }
  let schedule = profile.charging_schedule
  let start = schedule_start_epoch(profile, now_epoch)
  push_offset(start, now_epoch, horizon, points)
  match recurrence_span(profile) {
    Some(span) => {
      let mut index = 0
      if now_epoch > start {
        index = (now_epoch - start) / span
      }
      while start + index * span < horizon {
        let cycle_start = start + index * span
        push_offset(cycle_start, now_epoch, horizon, points)
        match schedule.duration {
          Some(span_length) => {
            let covered = if span_length < span { span_length } else { span }
            push_offset(cycle_start + covered, now_epoch, horizon, points)
          }
          None => ()
        }
        for period in schedule.charging_schedule_period {
          push_offset(
            cycle_start + period.start_period,
            now_epoch,
            horizon,
            points,
          )
        }
        index = index + 1
      }
    }
    None => {
      match schedule.duration {
        Some(span) => push_offset(start + span, now_epoch, horizon, points)
        None => ()
      }
      for period in schedule.charging_schedule_period {
        push_offset(start + period.start_period, now_epoch, horizon, points)
      }
    }
  }
}

///|
/// The composite schedule is computed over `[now, now + duration)`. At every
/// boundary the highest stack level among the profiles that cover that instant
/// wins; a profile whose validTo or schedule duration ends mid-window gives way
/// to the lower profile, so the returned periods contain the fallback.
pub fn ChargePoint::composite_schedule_with_unit(
  self : ChargePoint,
  connector_id : Int32,
  now : String,
  duration : Int32,
  requested_unit : String?,
) -> @ocpp16.ChargingSchedule? {
  let now_epoch = match parse_iso(now) {
    Some(value) => value
    None => return None
  }
  if duration <= 0 {
    return None
  }
  let horizon = now_epoch + duration
  let points : Array[Int32] = [0, duration]
  // Both the station-wide cap (connector 0) and the connector's own profiles
  // shape the curve, so every participating profile contributes boundaries:
  // validity ends, schedule start and duration, period starts — and for a
  // Recurring profile the same points repeated in every cycle of the window.
  for item in self.profiles {
    if item.0 == connector_id || item.0 == 0 {
      collect_profile_boundaries(item.1, now_epoch, horizon, points)
    }
  }
  let ordered = unique_sorted(points)
  let periods : Array[@ocpp16.ChargingSchedulePeriod] = []
  let mut unit = "A"
  for index in 0..<(ordered.length() - 1) {
    let offset = ordered[index]
    let at = now_epoch + offset
    let station = self.select_profile(0, "ChargePointMaxProfile", at, now_epoch)
    let tx = match
      self.select_profile(connector_id, "TxProfile", at, now_epoch) {
      Some(profile) => Some(profile)
      None =>
        self.select_profile(connector_id, "TxDefaultProfile", at, now_epoch)
    }
    let station_current = match station {
      Some(profile) => current_at(profile, at, now_epoch, self.voltage)
      None => None
    }
    let tx_current = match tx {
      Some(profile) => current_at(profile, at, now_epoch, self.voltage)
      None => None
    }
    let effective = match (tx_current, station_current) {
      (Some(tx_value), Some(station_value)) =>
        Some(if tx_value < station_value { tx_value } else { station_value })
      (Some(value), None) => Some(value)
      (None, Some(value)) => Some(value)
      (None, None) => None
    }
    match effective {
      Some(current_value) => {
        let out_unit = match requested_unit {
          Some(unit) => unit
          None =>
            match tx {
              Some(profile) => profile.charging_schedule.charging_rate_unit
              None =>
                match station {
                  Some(profile) => profile.charging_schedule.charging_rate_unit
                  None => "A"
                }
            }
        }
        let out_phases = match tx {
          Some(profile) => phases_at(profile, at, now_epoch)
          None =>
            match station {
              Some(profile) => phases_at(profile, at, now_epoch)
              None => 3
            }
        }
        // Either schedule may declare a minimum rate; the effective current
        // must satisfy both, so the stricter minimum applies to the pause.
        let tx_minimum = match tx {
          Some(profile) => min_current_at(profile, at, now_epoch, self.voltage)
          None => None
        }
        let station_minimum = match station {
          Some(profile) => min_current_at(profile, at, now_epoch, self.voltage)
          None => None
        }
        let minimum = match (tx_minimum, station_minimum) {
          (Some(tx_value), Some(station_value)) =>
            Some(
              if tx_value > station_value {
                tx_value
              } else {
                station_value
              },
            )
          (Some(value), None) => Some(value)
          (None, Some(value)) => Some(value)
          (None, None) => None
        }
        let paused = match minimum {
          Some(value) => current_value < value
          None => false
        }
        let limit = if paused {
          0.0
        } else if out_unit == "A" {
          current_value
        } else {
          current_value * self.voltage * out_phases.to_double()
        }
        unit = out_unit
        let duplicate = if periods.length() > 0 {
          let last = periods[periods.length() - 1]
          last.limit == limit && last.number_phases == Some(out_phases)
        } else {
          false
        }
        if !duplicate {
          periods.push({
            start_period: offset,
            limit,
            number_phases: Some(out_phases),
          })
        }
      }
      None => ()
    }
  }
  if periods.length() == 0 {
    return None
  }
  let schedule : @ocpp16.ChargingSchedule = {
    duration: Some(duration),
    start_schedule: Some(now),
    charging_rate_unit: unit,
    charging_schedule_period: periods,
    min_charging_rate: None,
  }
  Some(schedule)
}

///|
pub fn ChargePoint::composite_schedule(
  self : ChargePoint,
  connector_id : Int32,
  now : String,
  duration : Int32,
) -> @ocpp16.ChargingSchedule? {
  self.composite_schedule_with_unit(connector_id, now, duration, None)
}

///|
/// Highest stack level for one purpose at one instant. ChargePointMaxProfile is
/// stored on connector 0; transaction profiles are stored per connector.
fn ChargePoint::select_profile(
  self : ChargePoint,
  connector_id : Int32,
  purpose : String,
  at : Int32,
  now_epoch : Int32,
) -> @ocpp16.ChargingProfile? {
  let mut best : @ocpp16.ChargingProfile? = None
  for item in self.profiles {
    let transaction_ok = if purpose == "TxProfile" {
      match item.1.transaction_id {
        Some(id) =>
          match self.transaction_16 {
            Some(current) => current == id
            None => false
          }
        None => true
      }
    } else {
      true
    }
    if item.0 == connector_id &&
      item.1.charging_profile_purpose == purpose &&
      transaction_ok &&
      profile_covers(item.1, at, now_epoch) &&
      limit_at(item.1, at, now_epoch) is Some(_) {
      match best {
        None => best = Some(item.1)
        Some(current) =>
          if item.1.stack_level > current.stack_level {
            best = Some(item.1)
          }
      }
    }
  }
  best
}

///|

///|
/// Offset inside the schedule at `at`, or None when the schedule does not cover
/// that instant. Recurring profiles repeat daily or weekly from startSchedule.
fn schedule_offset(
  profile : @ocpp16.ChargingProfile,
  at : Int32,
  now_epoch : Int32,
) -> Int32? {
  let explicit_start = match profile.charging_schedule.start_schedule {
    Some(value) => parse_iso(value)
    None => None
  }
  let start = match explicit_start {
    Some(value) => value
    None =>
      match profile.valid_from {
        Some(value) =>
          match parse_iso(value) {
            Some(epoch) => epoch
            None => now_epoch
          }
        None => now_epoch
      }
  }
  if at < start {
    return None
  }
  let elapsed = at - start
  match explicit_start {
    None =>
      // No startSchedule: the schedule begins at validFrom (or now) and, when
      // it declares a duration, stops covering the window once it runs out.
      match profile.charging_schedule.duration {
        Some(span) => if elapsed < span { Some(elapsed) } else { None }
        None => Some(elapsed)
      }
    Some(_) =>
      if profile.charging_profile_kind == "Recurring" {
        let span = match profile.recurrency_kind {
          Some("Weekly") => 604800
          _ => 86400
        }
        let cycle = elapsed % span
        match profile.charging_schedule.duration {
          Some(duration) => if cycle < duration { Some(cycle) } else { None }
          None => Some(cycle)
        }
      } else {
        match profile.charging_schedule.duration {
          Some(duration) =>
            if elapsed < duration {
              Some(elapsed)
            } else {
              None
            }
          None => Some(elapsed)
        }
      }
  }
}

///|
fn profile_covers(
  profile : @ocpp16.ChargingProfile,
  at : Int32,
  now_epoch : Int32,
) -> Bool {
  let from_ok = match profile.valid_from {
    Some(value) =>
      match parse_iso(value) {
        Some(epoch) => at >= epoch
        None => true
      }
    None => true
  }
  let to_ok = match profile.valid_to {
    Some(value) =>
      match parse_iso(value) {
        Some(epoch) => at < epoch
        None => true
      }
    None => true
  }
  from_ok && to_ok && schedule_offset(profile, at, now_epoch) is Some(_)
}

///|
fn current_at(
  profile : @ocpp16.ChargingProfile,
  at : Int32,
  now_epoch : Int32,
  voltage : Double,
) -> Double? {
  match limit_at(profile, at, now_epoch) {
    Some(value) =>
      if profile.charging_schedule.charging_rate_unit == "A" {
        Some(value)
      } else {
        Some(value / (voltage * phases_at(profile, at, now_epoch).to_double()))
      }
    None => None
  }
}

///|
fn min_current_at(
  profile : @ocpp16.ChargingProfile,
  at : Int32,
  now_epoch : Int32,
  voltage : Double,
) -> Double? {
  match profile.charging_schedule.min_charging_rate {
    Some(value) =>
      if profile.charging_schedule.charging_rate_unit == "A" {
        Some(value)
      } else {
        Some(value / (voltage * phases_at(profile, at, now_epoch).to_double()))
      }
    None => None
  }
}

///|
fn phases_at(
  profile : @ocpp16.ChargingProfile,
  at : Int32,
  now_epoch : Int32,
) -> Int32 {
  let offset = match schedule_offset(profile, at, now_epoch) {
    Some(value) => value
    None => 0
  }
  let mut phases = 3
  for period in profile.charging_schedule.charging_schedule_period {
    if period.start_period <= offset {
      phases = match period.number_phases {
        Some(value) => value
        None => 3
      }
    }
  }
  phases
}

///|
fn limit_at(
  profile : @ocpp16.ChargingProfile,
  at : Int32,
  now_epoch : Int32,
) -> Double? {
  let offset = match schedule_offset(profile, at, now_epoch) {
    Some(value) => value
    None => return None
  }
  let mut limit : Double? = None
  for period in profile.charging_schedule.charging_schedule_period {
    if period.start_period <= offset {
      limit = Some(period.limit)
    }
  }
  limit
}

///|
fn unique_sorted(values : Array[Int32]) -> Array[Int32] {
  let result : Array[Int32] = []
  for value in values {
    let mut duplicate = false
    for existing in result {
      if existing == value {
        duplicate = true
      }
    }
    if !duplicate {
      result.push(value)
    }
  }
  let mut index = 1
  while index < result.length() {
    let current = result[index]
    let mut position = index - 1
    while position >= 0 && result[position] > current {
      result[position + 1] = result[position]
      position = position - 1
    }
    result[position + 1] = current
    index = index + 1
  }
  result
}

///|
fn parse_iso(text : String) -> Int32? {
  let length = text.length()
  if length != 20 && length != 25 {
    return None
  }
  let ch = fn(index : Int32) -> Int32? {
    match text.get_char(index) {
      Some(value) => Some(value.to_int())
      None => None
    }
  }
  let digit = fn(index : Int32) -> Int32? {
    match ch(index) {
      Some(code) =>
        if code >= 48 && code <= 57 {
          Some(code - 48)
        } else {
          None
        }
      None => None
    }
  }
  let two = fn(index : Int32) -> Int32? {
    match (digit(index), digit(index + 1)) {
      (Some(a), Some(b)) => Some(a * 10 + b)
      _ => None
    }
  }
  if ch(4) != Some(45) ||
    ch(7) != Some(45) ||
    ch(10) != Some(84) ||
    ch(13) != Some(58) ||
    ch(16) != Some(58) {
    return None
  }
  let zone_ok = if length == 20 {
    ch(19) == Some(90)
  } else {
    let sign_ok = ch(19) == Some(43) || ch(19) == Some(45)
    sign_ok && ch(22) == Some(58)
  }
  if !zone_ok {
    return None
  }
  match (digit(0), digit(1), digit(2), digit(3)) {
    (Some(a), Some(b), Some(c), Some(d)) => {
      let year = a * 1000 + b * 100 + c * 10 + d
      match (two(5), two(8), two(11), two(14), two(17)) {
        (Some(month), Some(day), Some(hour), Some(minute), Some(second)) => {
          let base = epoch_of(year, month, day, hour, minute, second)
          if length == 20 {
            Some(base)
          } else {
            match (digit(20), digit(21), digit(23), digit(24)) {
              (Some(h1), Some(h2), Some(m1), Some(m2)) => {
                let offset = (h1 * 10 + h2) * 3600 + (m1 * 10 + m2) * 60
                let sign = if ch(19) == Some(43) { 1 } else { -1 }
                Some(base - sign * offset)
              }
              _ => None
            }
          }
        }
        _ => None
      }
    }
    _ => None
  }
}

///|
fn epoch_of(
  year : Int32,
  month : Int32,
  day : Int32,
  hour : Int32,
  minute : Int32,
  second : Int32,
) -> Int32 {
  days_from_civil(year, month, day) * 86400 + hour * 3600 + minute * 60 + second
}

///|
fn days_from_civil(year : Int32, month : Int32, day : Int32) -> Int32 {
  let y = if month <= 2 { year - 1 } else { year }
  let era = (if y >= 0 { y } else { y - 399 }) / 400
  let yoe = y - era * 400
  let shifted = if month > 2 { month - 3 } else { month + 9 }
  let doy = (153 * shifted + 2) / 5 + day - 1
  let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
  era * 146097 + doe - 719468
}

///|
pub fn ChargePoint::profile_count(self : ChargePoint) -> Int32 {
  self.profiles.length()
}

///|
/// Apply a configuration change. Unknown keys are refused with the OCPP status
/// code rather than being stored silently.
pub fn ChargePoint::set_config(
  self : ChargePoint,
  key : String,
  value : String,
) -> String {
  for item in self.readonly_keys {
    if item == key {
      return "Rejected"
    }
  }
  let writable = key == "WebSocketPingInterval" ||
    key == "MeterValueSampleInterval"
  if !writable {
    return "NotSupported"
  }
  let next : Array[(String, String)] = []
  for item in self.config {
    if item.0 == key {
      next.push((key, value))
    } else {
      next.push(item)
    }
  }
  self.config = next
  "Accepted"
}

///|
pub fn ChargePoint::config(self : ChargePoint) -> Array[(String, String)] {
  self.config
}

///|
/// Clear the authorization cache; the local list is separate and unaffected.
pub fn ChargePoint::clear_cache(self : ChargePoint) -> Unit {
  self.auth_cache = []
}

///|
pub fn ChargePoint::cache_tag(self : ChargePoint, tag : String) -> Unit {
  self.auth_cache.push(tag)
}

///|
pub fn ChargePoint::cache_size(self : ChargePoint) -> Int32 {
  self.auth_cache.length()
}

///|
pub fn ChargePoint::set_available(self : ChargePoint, available : Bool) -> Unit {
  if available {
    if self.connector != @schema.ConnectorStatus::Charging {
      self.connector = @schema.ConnectorStatus::Available
    }
  } else {
    self.connector = @schema.ConnectorStatus::Unavailable
  }
}

///|
pub fn ChargePoint::unlock(self : ChargePoint) -> Unit {
  if self.connector != @schema.ConnectorStatus::Available {
    self.connector = @schema.ConnectorStatus::Available
    self.transaction_16 = None
  }
}

///|
pub fn ChargePoint::reset(self : ChargePoint) -> Unit {
  self.transaction_16 = None
  self.connector = @schema.ConnectorStatus::Available
  self.booted = false
}

///|
pub fn ChargePoint::store_firmware(
  self : ChargePoint,
  location : String,
  date : String,
  retries : Int32?,
  retry_interval : Int32?,
) -> Unit {
  self.firmware = Some((location, date))
  self.firmware_retries = retries
  self.firmware_retry_interval = retry_interval
}

///|
pub fn ChargePoint::store_diagnostics(
  self : ChargePoint,
  location : String?,
  retries : Int32?,
  retry_interval : Int32?,
  start : String?,
  stop : String?,
) -> Unit {
  self.diagnostics_location = location
  self.diagnostics_retries = retries
  self.diagnostics_retry_interval = retry_interval
  self.diagnostics_start = start
  self.diagnostics_stop = stop
}

///|
pub fn ChargePoint::firmware_retries(self : ChargePoint) -> Int32? {
  self.firmware_retries
}

///|
pub fn ChargePoint::diagnostics_location(self : ChargePoint) -> String? {
  self.diagnostics_location
}

///|
pub fn ChargePoint::diagnostics_retries(self : ChargePoint) -> Int32? {
  self.diagnostics_retries
}

///|
pub fn ChargePoint::diagnostics_retry_interval(self : ChargePoint) -> Int32? {
  self.diagnostics_retry_interval
}

///|
pub fn ChargePoint::diagnostics_start(self : ChargePoint) -> String? {
  self.diagnostics_start
}

///|
pub fn ChargePoint::diagnostics_stop(self : ChargePoint) -> String? {
  self.diagnostics_stop
}

///|
pub fn ChargePoint::firmware(self : ChargePoint) -> (String, String)? {
  self.firmware
}

///|
pub fn ChargePoint::register_vendor(
  self : ChargePoint,
  vendor : String,
) -> Unit {
  self.vendors.push(vendor)
}

///|
/// DataTransfer is vendor-specific: only registered vendors get Accepted.
pub fn ChargePoint::data_transfer(
  self : ChargePoint,
  vendor : String,
  message_id : String?,
) -> String {
  let mut known = false
  for item in self.vendors {
    if item == vendor {
      known = true
    }
  }
  if !known {
    return "UnknownVendorId"
  }
  match message_id {
    None => "Accepted"
    Some(message) => {
      let mut routed = false
      for item in self.message_routes {
        if item.0 == vendor && item.1 == message {
          routed = true
        }
      }
      if routed {
        "Accepted"
      } else {
        "UnknownMessageId"
      }
    }
  }
}

///|
pub fn ChargePoint::register_message(
  self : ChargePoint,
  vendor : String,
  message : String,
) -> Unit {
  self.message_routes.push((vendor, message))
}

///|
pub fn ChargePoint::set_firmware_status(
  self : ChargePoint,
  status : String,
) -> Unit {
  self.firmware_status = status
}

///|
pub fn ChargePoint::firmware_status(self : ChargePoint) -> String {
  self.firmware_status
}

///|
pub fn ChargePoint::set_diagnostics_status(
  self : ChargePoint,
  status : String,
) -> Unit {
  self.diagnostics_status = status
}

///|
pub fn ChargePoint::diagnostics_status(self : ChargePoint) -> String {
  self.diagnostics_status
}

///|
pub fn ChargePoint::trigger(self : ChargePoint, message : String) -> Unit {
  self.last_trigger = Some(message)
}

///|
pub fn ChargePoint::last_trigger(self : ChargePoint) -> String? {
  self.last_trigger
}

///|
pub fn ChargePoint::is_readonly(self : ChargePoint, key : String) -> Bool {
  let mut found = false
  for item in self.readonly_keys {
    if item == key {
      found = true
    }
  }
  found
}
