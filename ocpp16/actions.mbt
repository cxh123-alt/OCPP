// The 1.6J action table: which payload belongs to which action name, and
// which direction it travels. Keeping direction here lets a session reject a
// request that arrives from the wrong side before decoding it.

///|
#derive(Debug, Eq)
pub(all) enum Request {
  BootNotification(BootNotification)
  Heartbeat
  Authorize(Authorize)
  StartTransaction(StartTransaction)
  StopTransaction(StopTransaction)
  MeterValues(MeterValues)
  StatusNotification(StatusNotification)
  RemoteStartTransaction(RemoteStartTransaction)
  RemoteStopTransaction(RemoteStopTransaction)
  ChangeConfiguration(ChangeConfiguration)
  GetConfiguration(GetConfiguration)
  TriggerMessage(TriggerMessage)
  GetDiagnostics(GetDiagnostics)
  DiagnosticsStatusNotification(DiagnosticsStatusNotification)
  FirmwareStatusNotification(FirmwareStatusNotification)
  Reset(Reset)
  ChangeAvailability(ChangeAvailability)
  ClearCache
  DataTransfer(DataTransfer)
  UnlockConnector(UnlockConnector)
  UpdateFirmware(UpdateFirmware)
  GetLocalListVersion
  SendLocalList(SendLocalList)
  ReserveNow(ReserveNow)
  CancelReservation(CancelReservation)
  SetChargingProfile(SetChargingProfile)
  ClearChargingProfile(ClearChargingProfile)
  GetCompositeSchedule(GetCompositeSchedule)
}

///|
pub fn Request::action(self : Request) -> String {
  match self {
    BootNotification(_) => "BootNotification"
    Heartbeat => "Heartbeat"
    Authorize(_) => "Authorize"
    StartTransaction(_) => "StartTransaction"
    StopTransaction(_) => "StopTransaction"
    MeterValues(_) => "MeterValues"
    StatusNotification(_) => "StatusNotification"
    RemoteStartTransaction(_) => "RemoteStartTransaction"
    RemoteStopTransaction(_) => "RemoteStopTransaction"
    ChangeConfiguration(_) => "ChangeConfiguration"
    GetConfiguration(_) => "GetConfiguration"
    TriggerMessage(_) => "TriggerMessage"
    GetDiagnostics(_) => "GetDiagnostics"
    DiagnosticsStatusNotification(_) => "DiagnosticsStatusNotification"
    FirmwareStatusNotification(_) => "FirmwareStatusNotification"
    Reset(_) => "Reset"
    ChangeAvailability(_) => "ChangeAvailability"
    ClearCache => "ClearCache"
    DataTransfer(_) => "DataTransfer"
    UnlockConnector(_) => "UnlockConnector"
    UpdateFirmware(_) => "UpdateFirmware"
    GetLocalListVersion => "GetLocalListVersion"
    SendLocalList(_) => "SendLocalList"
    ReserveNow(_) => "ReserveNow"
    CancelReservation(_) => "CancelReservation"
    SetChargingProfile(_) => "SetChargingProfile"
    ClearChargingProfile(_) => "ClearChargingProfile"
    GetCompositeSchedule(_) => "GetCompositeSchedule"
  }
}

///|
pub fn Request::to_json(self : Request) -> Json {
  match self {
    BootNotification(value) => value.to_json()
    Heartbeat => @schema.obj([])
    Authorize(value) => value.to_json()
    StartTransaction(value) => value.to_json()
    StopTransaction(value) => value.to_json()
    MeterValues(value) => value.to_json()
    StatusNotification(value) => value.to_json()
    RemoteStartTransaction(value) => value.to_json()
    RemoteStopTransaction(value) => value.to_json()
    ChangeConfiguration(value) => value.to_json()
    GetConfiguration(value) => value.to_json()
    TriggerMessage(value) => value.to_json()
    GetDiagnostics(value) => value.to_json()
    DiagnosticsStatusNotification(value) => value.to_json()
    FirmwareStatusNotification(value) => value.to_json()
    Reset(value) => value.to_json()
    ChangeAvailability(value) => value.to_json()
    ClearCache => @schema.obj([])
    DataTransfer(value) => value.to_json()
    UnlockConnector(value) => value.to_json()
    UpdateFirmware(value) => value.to_json()
    GetLocalListVersion => @schema.obj([])
    SendLocalList(value) => value.to_json()
    ReserveNow(value) => value.to_json()
    CancelReservation(value) => value.to_json()
    SetChargingProfile(value) => value.to_json()
    ClearChargingProfile(value) => value.to_json()
    GetCompositeSchedule(value) => value.to_json()
  }
}

///|
/// Decode a payload using the action name. Unknown names are reported as
/// `UnknownCode` so callers have one error type for every bad message.
pub fn request_of(
  action : String,
  payload : Json,
) -> Request raise @schema.SchemaError {
  match action {
    "BootNotification" => BootNotification(BootNotification::from_json(payload))
    "Heartbeat" => Heartbeat
    "Authorize" => Authorize(Authorize::from_json(payload))
    "StartTransaction" => StartTransaction(StartTransaction::from_json(payload))
    "StopTransaction" => StopTransaction(StopTransaction::from_json(payload))
    "MeterValues" => MeterValues(MeterValues::from_json(payload))
    "StatusNotification" =>
      StatusNotification(StatusNotification::from_json(payload))
    "RemoteStartTransaction" =>
      RemoteStartTransaction(RemoteStartTransaction::from_json(payload))
    "RemoteStopTransaction" =>
      RemoteStopTransaction(RemoteStopTransaction::from_json(payload))
    "ChangeConfiguration" =>
      ChangeConfiguration(ChangeConfiguration::from_json(payload))
    "GetConfiguration" => GetConfiguration(GetConfiguration::from_json(payload))
    "TriggerMessage" => TriggerMessage(TriggerMessage::from_json(payload))
    "GetDiagnostics" => GetDiagnostics(GetDiagnostics::from_json(payload))
    "DiagnosticsStatusNotification" =>
      DiagnosticsStatusNotification(
        DiagnosticsStatusNotification::from_json(payload),
      )
    "FirmwareStatusNotification" =>
      FirmwareStatusNotification(FirmwareStatusNotification::from_json(payload))
    "Reset" => Reset(Reset::from_json(payload))
    "ChangeAvailability" =>
      ChangeAvailability(ChangeAvailability::from_json(payload))
    "ClearCache" => ClearCache
    "DataTransfer" => DataTransfer(DataTransfer::from_json(payload))
    "UnlockConnector" => UnlockConnector(UnlockConnector::from_json(payload))
    "UpdateFirmware" => UpdateFirmware(UpdateFirmware::from_json(payload))
    "GetLocalListVersion" => GetLocalListVersion
    "SendLocalList" => SendLocalList(SendLocalList::from_json(payload))
    "ReserveNow" => ReserveNow(ReserveNow::from_json(payload))
    "CancelReservation" =>
      CancelReservation(CancelReservation::from_json(payload))
    "SetChargingProfile" =>
      SetChargingProfile(SetChargingProfile::from_json(payload))
    "ClearChargingProfile" =>
      ClearChargingProfile(ClearChargingProfile::from_json(payload))
    "GetCompositeSchedule" =>
      GetCompositeSchedule(GetCompositeSchedule::from_json(payload))
    _ => raise @schema.UnknownCode(action)
  }
}

///|
/// True when the charge point is the sender, false for central system calls.
pub fn from_charge_point(action : String) -> Bool {
  match action {
    "BootNotification" | "Heartbeat" | "Authorize" => true
    "StartTransaction" | "StopTransaction" | "MeterValues" => true
    "StatusNotification" => true
    "DataTransfer" => true
    "DiagnosticsStatusNotification" => true
    "FirmwareStatusNotification" => true
    _ => false
  }
}
