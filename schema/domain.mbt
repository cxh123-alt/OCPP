// Values shared by the 1.6J protocol. The library keeps the wire names of one
// revision instead of one type with a version flag, because a silent mismatch
// is the usual source of bugs.

///|
#derive(Debug, Eq)
pub(all) enum RegistrationStatus {
  Accepted
  Pending
  Rejected
}

///|
pub fn RegistrationStatus::code(self : RegistrationStatus) -> String {
  match self {
    Accepted => "Accepted"
    Pending => "Pending"
    Rejected => "Rejected"
  }
}

///|
pub fn registration_status(text : String) -> RegistrationStatus? {
  match text {
    "Accepted" => Some(Accepted)
    "Pending" => Some(Pending)
    "Rejected" => Some(Rejected)
    _ => None
  }
}

///|
#derive(Debug, Eq)
pub(all) enum AuthorizationStatus {
  Accepted
  Blocked
  Expired
  Invalid
  ConcurrentTx
}

///|
pub fn AuthorizationStatus::code(self : AuthorizationStatus) -> String {
  match self {
    Accepted => "Accepted"
    Blocked => "Blocked"
    Expired => "Expired"
    Invalid => "Invalid"
    ConcurrentTx => "ConcurrentTx"
  }
}

///|
pub fn authorization_status(text : String) -> AuthorizationStatus? {
  match text {
    "Accepted" => Some(Accepted)
    "Blocked" => Some(Blocked)
    "Expired" => Some(Expired)
    "Invalid" => Some(Invalid)
    "ConcurrentTx" => Some(ConcurrentTx)
    _ => None
  }
}

///|
#derive(Debug, Eq)
pub(all) enum ConnectorStatus {
  Available
  Preparing
  Charging
  SuspendedEVSE
  SuspendedEV
  Finishing
  Reserved
  Unavailable
  Faulted
}

///|
pub fn ConnectorStatus::code(self : ConnectorStatus) -> String {
  match self {
    Available => "Available"
    Preparing => "Preparing"
    Charging => "Charging"
    SuspendedEVSE => "SuspendedEVSE"
    SuspendedEV => "SuspendedEV"
    Finishing => "Finishing"
    Reserved => "Reserved"
    Unavailable => "Unavailable"
    Faulted => "Faulted"
  }
}

///|
pub fn connector_status(text : String) -> ConnectorStatus? {
  match text {
    "Available" => Some(Available)
    "Preparing" => Some(Preparing)
    "Charging" => Some(Charging)
    "SuspendedEVSE" => Some(SuspendedEVSE)
    "SuspendedEV" => Some(SuspendedEV)
    "Finishing" => Some(Finishing)
    "Reserved" => Some(Reserved)
    "Unavailable" => Some(Unavailable)
    "Faulted" => Some(Faulted)
    _ => None
  }
}

///|
#derive(Debug, Eq)
pub(all) enum ResetKind {
  Soft
  Hard
}

///|
pub fn ResetKind::code(self : ResetKind) -> String {
  match self {
    Soft => "Soft"
    Hard => "Hard"
  }
}

///|
pub fn reset_kind(text : String) -> ResetKind? {
  match text {
    "Soft" => Some(Soft)
    "Hard" => Some(Hard)
    _ => None
  }
}

///|
#derive(Debug, Eq)
pub(all) enum RequestStatus {
  Accepted
  Rejected
}

///|
pub fn RequestStatus::code(self : RequestStatus) -> String {
  match self {
    Accepted => "Accepted"
    Rejected => "Rejected"
  }
}

///|
pub fn request_status(text : String) -> RequestStatus? {
  match text {
    "Accepted" => Some(Accepted)
    "Rejected" => Some(Rejected)
    _ => None
  }
}

///|
/// A UTC timestamp with the second precision OCPP uses.
#derive(Debug, Eq)
pub(all) struct ClockTime {
  year : Int32
  month : Int32
  day : Int32
  hour : Int32
  minute : Int32
  second : Int32
}

///|
pub fn ClockTime::iso(self : ClockTime) -> String {
  let out = StringBuilder()
  push_padded(out, self.year, 4)
  out.write_char('-')
  push_padded(out, self.month, 2)
  out.write_char('-')
  push_padded(out, self.day, 2)
  out.write_char('T')
  push_padded(out, self.hour, 2)
  out.write_char(':')
  push_padded(out, self.minute, 2)
  out.write_char(':')
  push_padded(out, self.second, 2)
  out.write_char('Z')
  out.to_string()
}

///|
/// Seconds since the Unix epoch. Timeout tables compare integers, not strings.
pub fn ClockTime::epoch(self : ClockTime) -> Int32 {
  days_from_civil(self.year, self.month, self.day) * 86400 +
  self.hour * 3600 +
  self.minute * 60 +
  self.second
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
fn push_padded(out : StringBuilder, value : Int32, width : Int32) -> Unit {
  let mut divisor = 1
  for _ in 1..<width {
    divisor = divisor * 10
  }
  let mut rest = value
  while divisor > 0 {
    let digit = rest / divisor
    rest = rest % divisor
    out.write_char(Int32::unsafe_to_char(48 + digit))
    divisor = divisor / 10
  }
}

///|
pub fn ClockTime::advance(self : ClockTime, seconds : Int32) -> ClockTime {
  let total = self.hour * 3600 + self.minute * 60 + self.second + seconds
  {
    year: self.year,
    month: self.month,
    day: self.day,
    hour: total / 3600 % 24,
    minute: total / 60 % 60,
    second: total % 60,
  }
}

///|
#derive(Debug, Eq)
pub(all) enum ConfigurationStatus {
  Accepted
  Rejected
  RebootRequired
  NotSupported
}

///|
pub fn ConfigurationStatus::code(self : ConfigurationStatus) -> String {
  match self {
    Accepted => "Accepted"
    Rejected => "Rejected"
    RebootRequired => "RebootRequired"
    NotSupported => "NotSupported"
  }
}

///|
pub fn configuration_status(text : String) -> ConfigurationStatus? {
  match text {
    "Accepted" => Some(Accepted)
    "Rejected" => Some(Rejected)
    "RebootRequired" => Some(RebootRequired)
    "NotSupported" => Some(NotSupported)
    _ => None
  }
}
