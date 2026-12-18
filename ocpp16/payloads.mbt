// OCPP 1.6J payloads. The shapes are the ones a charger and a central system
// actually exchange in the core profile; optional fields that are rarely
// populated are kept optional rather than dropped, so a conforming peer can
// still send them.

///|
#derive(Debug, Eq)
pub(all) struct IdTagInfo {
  status : @schema.AuthorizationStatus
  expiry_date : String?
  parent_id_tag : String?
}

///|
pub fn IdTagInfo::to_json(self : IdTagInfo) -> Json {
  let fields : Array[(String, Json)] = [
    ("status", @schema.text(self.status.code())),
  ]
  match self.expiry_date {
    Some(value) => fields.push(("expiryDate", @schema.text(value)))
    None => ()
  }
  match self.parent_id_tag {
    Some(value) => fields.push(("parentIdTag", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn IdTagInfo::from_json(json : Json) -> IdTagInfo raise @schema.SchemaError {
  let status_text = @schema.get_string(json, "status")
  let status = match @schema.authorization_status(status_text) {
    Some(value) => value
    None => raise @schema.UnknownCode(status_text)
  }
  {
    status,
    expiry_date: @schema.opt_string(json, "expiryDate"),
    parent_id_tag: @schema.opt_string(json, "parentIdTag"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct BootNotification {
  charge_point_model : String
  charge_point_vendor : String
  charge_point_serial_number : String?
  firmware_version : String?
  iccid : String?
  imsi : String?
  meter_serial_number : String?
  meter_type : String?
}

///|
pub fn BootNotification::to_json(self : BootNotification) -> Json {
  let fields : Array[(String, Json)] = [
    ("chargePointModel", @schema.text(self.charge_point_model)),
    ("chargePointVendor", @schema.text(self.charge_point_vendor)),
  ]
  push_opt(fields, "chargePointSerialNumber", self.charge_point_serial_number)
  push_opt(fields, "firmwareVersion", self.firmware_version)
  push_opt(fields, "iccid", self.iccid)
  push_opt(fields, "imsi", self.imsi)
  push_opt(fields, "meterSerialNumber", self.meter_serial_number)
  push_opt(fields, "meterType", self.meter_type)
  @schema.obj(fields)
}

///|
pub fn BootNotification::from_json(
  json : Json,
) -> BootNotification raise @schema.SchemaError {
  {
    charge_point_model: @schema.get_string(json, "chargePointModel"),
    charge_point_vendor: @schema.get_string(json, "chargePointVendor"),
    charge_point_serial_number: @schema.opt_string(
      json, "chargePointSerialNumber",
    ),
    firmware_version: @schema.opt_string(json, "firmwareVersion"),
    iccid: @schema.opt_string(json, "iccid"),
    imsi: @schema.opt_string(json, "imsi"),
    meter_serial_number: @schema.opt_string(json, "meterSerialNumber"),
    meter_type: @schema.opt_string(json, "meterType"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct BootNotificationResponse {
  status : @schema.RegistrationStatus
  current_time : String
  interval : Int32
}

///|
pub fn BootNotificationResponse::to_json(
  self : BootNotificationResponse,
) -> Json {
  @schema.obj([
    ("status", @schema.text(self.status.code())),
    ("currentTime", @schema.text(self.current_time)),
    ("interval", @schema.integer(self.interval)),
  ])
}

///|
pub fn BootNotificationResponse::from_json(
  json : Json,
) -> BootNotificationResponse raise @schema.SchemaError {
  let status_text = @schema.get_string(json, "status")
  let status = match @schema.registration_status(status_text) {
    Some(value) => value
    None => raise @schema.UnknownCode(status_text)
  }
  {
    status,
    current_time: @schema.get_string(json, "currentTime"),
    interval: @schema.get_int(json, "interval"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct HeartbeatResponse {
  current_time : String
}

///|
pub fn HeartbeatResponse::to_json(self : HeartbeatResponse) -> Json {
  @schema.obj([("currentTime", @schema.text(self.current_time))])
}

///|
pub fn HeartbeatResponse::from_json(
  json : Json,
) -> HeartbeatResponse raise @schema.SchemaError {
  { current_time: @schema.get_string(json, "currentTime"), }
}

///|
#derive(Debug, Eq)
pub(all) struct Authorize {
  id_tag : String
}

///|
pub fn Authorize::to_json(self : Authorize) -> Json {
  @schema.obj([("idTag", @schema.text(self.id_tag))])
}

///|
pub fn Authorize::from_json(json : Json) -> Authorize raise @schema.SchemaError {
  { id_tag: @schema.get_string(json, "idTag"), }
}

///|
#derive(Debug, Eq)
pub(all) struct AuthorizeResponse {
  id_tag_info : IdTagInfo
}

///|
pub fn AuthorizeResponse::to_json(self : AuthorizeResponse) -> Json {
  @schema.obj([("idTagInfo", self.id_tag_info.to_json())])
}

///|
pub fn AuthorizeResponse::from_json(
  json : Json,
) -> AuthorizeResponse raise @schema.SchemaError {
  { id_tag_info: IdTagInfo::from_json(@schema.get_object(json, "idTagInfo")), }
}

///|
#derive(Debug, Eq)
pub(all) struct StartTransaction {
  connector_id : Int32
  id_tag : String
  meter_start : Int32
  reservation_id : Int32?
  timestamp : String
}

///|
pub fn StartTransaction::to_json(self : StartTransaction) -> Json {
  let fields : Array[(String, Json)] = [
    ("connectorId", @schema.integer(self.connector_id)),
    ("idTag", @schema.text(self.id_tag)),
    ("meterStart", @schema.integer(self.meter_start)),
    ("timestamp", @schema.text(self.timestamp)),
  ]
  match self.reservation_id {
    Some(value) => fields.push(("reservationId", @schema.integer(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn StartTransaction::from_json(
  json : Json,
) -> StartTransaction raise @schema.SchemaError {
  {
    connector_id: @schema.get_int(json, "connectorId"),
    id_tag: @schema.get_string(json, "idTag"),
    meter_start: @schema.get_int(json, "meterStart"),
    reservation_id: @schema.opt_int(json, "reservationId"),
    timestamp: @schema.get_string(json, "timestamp"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct StartTransactionResponse {
  transaction_id : Int32
  id_tag_info : IdTagInfo
}

///|
pub fn StartTransactionResponse::to_json(
  self : StartTransactionResponse,
) -> Json {
  @schema.obj([
    ("transactionId", @schema.integer(self.transaction_id)),
    ("idTagInfo", self.id_tag_info.to_json()),
  ])
}

///|
pub fn StartTransactionResponse::from_json(
  json : Json,
) -> StartTransactionResponse raise @schema.SchemaError {
  {
    transaction_id: @schema.get_int(json, "transactionId"),
    id_tag_info: IdTagInfo::from_json(@schema.get_object(json, "idTagInfo")),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct StopTransaction {
  transaction_id : Int32
  meter_stop : Int32
  timestamp : String
  reason : String?
  transaction_data : Array[MeterValue]?
}

///|
pub fn StopTransaction::to_json(self : StopTransaction) -> Json {
  let fields : Array[(String, Json)] = [
    ("transactionId", @schema.integer(self.transaction_id)),
    ("meterStop", @schema.integer(self.meter_stop)),
    ("timestamp", @schema.text(self.timestamp)),
  ]
  match self.reason {
    Some(value) => fields.push(("reason", @schema.text(value)))
    None => ()
  }
  match self.transaction_data {
    Some(values) =>
      fields.push(
        (
          "transactionData",
          Json::array(values.map(fn(item) { item.to_json() })),
        ),
      )
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn StopTransaction::from_json(
  json : Json,
) -> StopTransaction raise @schema.SchemaError {
  {
    transaction_id: @schema.get_int(json, "transactionId"),
    meter_stop: @schema.get_int(json, "meterStop"),
    timestamp: @schema.get_string(json, "timestamp"),
    reason: @schema.opt_string(json, "reason"),
    transaction_data: match @schema.opt_array(json, "transactionData") {
      Some(items) => Some(meter_values_of(items))
      None => None
    },
  }
}

///|
fn meter_values_of(
  items : Array[Json],
) -> Array[MeterValue] raise @schema.SchemaError {
  let result : Array[MeterValue] = []
  for item in items {
    result.push(MeterValue::from_json(item))
  }
  result
}

///|
#derive(Debug, Eq)
pub(all) struct StopTransactionResponse {
  id_tag_info : IdTagInfo?
}

///|
pub fn StopTransactionResponse::to_json(self : StopTransactionResponse) -> Json {
  let fields : Array[(String, Json)] = []
  match self.id_tag_info {
    Some(value) => fields.push(("idTagInfo", value.to_json()))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn StopTransactionResponse::from_json(
  json : Json,
) -> StopTransactionResponse raise @schema.SchemaError {
  let fields = @schema.object_of(json)
  let info = if fields.contains("idTagInfo") {
    Some(IdTagInfo::from_json(@schema.get_object(json, "idTagInfo")))
  } else {
    None
  }
  { id_tag_info: info, }
}

///|
#derive(Debug, Eq)
pub(all) struct SampledValue {
  value : String
  measurand : String?
  context : String?
  format : String?
  unit : String?
}

///|
pub fn SampledValue::to_json(self : SampledValue) -> Json {
  let fields : Array[(String, Json)] = [("value", @schema.text(self.value))]
  match self.measurand {
    Some(value) => fields.push(("measurand", @schema.text(value)))
    None => ()
  }
  match self.context {
    Some(value) => fields.push(("context", @schema.text(value)))
    None => ()
  }
  match self.format {
    Some(value) => fields.push(("format", @schema.text(value)))
    None => ()
  }
  match self.unit {
    Some(value) => fields.push(("unit", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn SampledValue::from_json(
  json : Json,
) -> SampledValue raise @schema.SchemaError {
  {
    value: @schema.get_string(json, "value"),
    measurand: @schema.opt_string(json, "measurand"),
    context: @schema.opt_string(json, "context"),
    format: @schema.opt_string(json, "format"),
    unit: @schema.opt_string(json, "unit"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct MeterValue {
  timestamp : String
  sampled_value : Array[SampledValue]
}

///|
pub fn MeterValue::to_json(self : MeterValue) -> Json {
  let samples : Array[Json] = []
  for sample in self.sampled_value {
    samples.push(sample.to_json())
  }
  @schema.obj([
    ("timestamp", @schema.text(self.timestamp)),
    ("sampledValue", Json::array(samples)),
  ])
}

///|
pub fn MeterValue::from_json(
  json : Json,
) -> MeterValue raise @schema.SchemaError {
  let items = @schema.get_array(json, "sampledValue")
  let samples : Array[SampledValue] = []
  for item in items {
    samples.push(SampledValue::from_json(item))
  }
  { timestamp: @schema.get_string(json, "timestamp"), sampled_value: samples, }
}

///|
#derive(Debug, Eq)
pub(all) struct MeterValues {
  connector_id : Int32
  transaction_id : Int32?
  meter_value : Array[MeterValue]
}

///|
pub fn MeterValues::to_json(self : MeterValues) -> Json {
  let values : Array[Json] = []
  for value in self.meter_value {
    values.push(value.to_json())
  }
  let fields : Array[(String, Json)] = [
    ("connectorId", @schema.integer(self.connector_id)),
    ("meterValue", Json::array(values)),
  ]
  match self.transaction_id {
    Some(value) => fields.push(("transactionId", @schema.integer(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn MeterValues::from_json(
  json : Json,
) -> MeterValues raise @schema.SchemaError {
  let items = @schema.get_array(json, "meterValue")
  let values : Array[MeterValue] = []
  for item in items {
    values.push(MeterValue::from_json(item))
  }
  {
    connector_id: @schema.get_int(json, "connectorId"),
    transaction_id: @schema.opt_int(json, "transactionId"),
    meter_value: values,
  }
}

///|
#derive(Debug, Eq)
pub(all) struct StatusNotification {
  connector_id : Int32
  error_code : String
  status : @schema.ConnectorStatus
  timestamp : String?
}

///|
pub fn StatusNotification::to_json(self : StatusNotification) -> Json {
  let fields : Array[(String, Json)] = [
    ("connectorId", @schema.integer(self.connector_id)),
    ("errorCode", @schema.text(self.error_code)),
    ("status", @schema.text(self.status.code())),
  ]
  match self.timestamp {
    Some(value) => fields.push(("timestamp", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn StatusNotification::from_json(
  json : Json,
) -> StatusNotification raise @schema.SchemaError {
  let status_text = @schema.get_string(json, "status")
  let status = match @schema.connector_status(status_text) {
    Some(value) => value
    None => raise @schema.UnknownCode(status_text)
  }
  {
    connector_id: @schema.get_int(json, "connectorId"),
    error_code: @schema.get_string(json, "errorCode"),
    status,
    timestamp: @schema.opt_string(json, "timestamp"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct RemoteStartTransaction {
  id_tag : String
  connector_id : Int32?
}

///|
pub fn RemoteStartTransaction::to_json(self : RemoteStartTransaction) -> Json {
  let fields : Array[(String, Json)] = [("idTag", @schema.text(self.id_tag))]
  match self.connector_id {
    Some(value) => fields.push(("connectorId", @schema.integer(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn RemoteStartTransaction::from_json(
  json : Json,
) -> RemoteStartTransaction raise @schema.SchemaError {
  {
    id_tag: @schema.get_string(json, "idTag"),
    connector_id: @schema.opt_int(json, "connectorId"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct RemoteStopTransaction {
  transaction_id : Int32
}

///|
pub fn RemoteStopTransaction::to_json(self : RemoteStopTransaction) -> Json {
  @schema.obj([("transactionId", @schema.integer(self.transaction_id))])
}

///|
pub fn RemoteStopTransaction::from_json(
  json : Json,
) -> RemoteStopTransaction raise @schema.SchemaError {
  { transaction_id: @schema.get_int(json, "transactionId"), }
}

///|
#derive(Debug, Eq)
pub(all) struct Reset {
  kind : @schema.ResetKind
}

///|
pub fn Reset::to_json(self : Reset) -> Json {
  @schema.obj([("type", @schema.text(self.kind.code()))])
}

///|
pub fn Reset::from_json(json : Json) -> Reset raise @schema.SchemaError {
  let kind_text = @schema.get_string(json, "type")
  let kind = match @schema.reset_kind(kind_text) {
    Some(value) => value
    None => raise @schema.UnknownCode(kind_text)
  }
  { kind, }
}

///|
#derive(Debug, Eq)
pub(all) struct RequestStatusResponse {
  status : @schema.RequestStatus
}

///|
pub fn RequestStatusResponse::to_json(self : RequestStatusResponse) -> Json {
  @schema.obj([("status", @schema.text(self.status.code()))])
}

///|
pub fn RequestStatusResponse::from_json(
  json : Json,
) -> RequestStatusResponse raise @schema.SchemaError {
  let status_text = @schema.get_string(json, "status")
  let status = match @schema.request_status(status_text) {
    Some(value) => value
    None => raise @schema.UnknownCode(status_text)
  }
  { status, }
}

///|
fn push_opt(
  fields : Array[(String, Json)],
  key : String,
  value : String?,
) -> Unit {
  match value {
    Some(text) => fields.push((key, @schema.text(text)))
    None => ()
  }
}

///|
#derive(Debug, Eq)
pub(all) struct ChangeConfiguration {
  key : String
  value : String
}

///|
pub fn ChangeConfiguration::to_json(self : ChangeConfiguration) -> Json {
  @schema.obj([
    ("key", @schema.text(self.key)),
    ("value", @schema.text(self.value)),
  ])
}

///|
pub fn ChangeConfiguration::from_json(
  json : Json,
) -> ChangeConfiguration raise @schema.SchemaError {
  {
    key: @schema.get_string(json, "key"),
    value: @schema.get_string(json, "value"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct ConfigurationKey {
  key : String
  is_readonly : Bool
  value : String?
}

///|
pub fn ConfigurationKey::to_json(self : ConfigurationKey) -> Json {
  let fields : Array[(String, Json)] = [
    ("key", @schema.text(self.key)),
    ("readonly", @schema.boolean(self.is_readonly)),
  ]
  match self.value {
    Some(value) => fields.push(("value", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn ConfigurationKey::from_json(
  json : Json,
) -> ConfigurationKey raise @schema.SchemaError {
  {
    key: @schema.get_string(json, "key"),
    is_readonly: @schema.get_bool(json, "readonly"),
    value: @schema.opt_string(json, "value"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct GetConfiguration {
  keys : Array[String]?
}

///|
pub fn GetConfiguration::to_json(self : GetConfiguration) -> Json {
  let fields : Array[(String, Json)] = []
  match self.keys {
    Some(keys) => {
      let items : Array[Json] = []
      for key in keys {
        items.push(@schema.text(key))
      }
      fields.push(("key", Json::array(items)))
    }
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn GetConfiguration::from_json(
  json : Json,
) -> GetConfiguration raise @schema.SchemaError {
  let keys = match @schema.opt_array(json, "key") {
    Some(items) => {
      let result : Array[String] = []
      for item in items {
        match item {
          Json::String(value) => result.push(value)
          _ => raise @schema.WrongType("key")
        }
      }
      Some(result)
    }
    None => None
  }
  { keys, }
}

///|
#derive(Debug, Eq)
pub(all) struct GetConfigurationResponse {
  configuration_key : Array[ConfigurationKey]
  unknown_key : Array[String]?
}

///|
pub fn GetConfigurationResponse::to_json(
  self : GetConfigurationResponse,
) -> Json {
  let items : Array[Json] = []
  for key in self.configuration_key {
    items.push(key.to_json())
  }
  let fields : Array[(String, Json)] = [
    ("configurationKey", Json::array(items)),
  ]
  match self.unknown_key {
    Some(keys) => {
      let raw : Array[Json] = []
      for key in keys {
        raw.push(@schema.text(key))
      }
      fields.push(("unknownKey", Json::array(raw)))
    }
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn GetConfigurationResponse::from_json(
  json : Json,
) -> GetConfigurationResponse raise @schema.SchemaError {
  let entries = @schema.get_array(json, "configurationKey")
  let configuration_key : Array[ConfigurationKey] = []
  for entry in entries {
    configuration_key.push(ConfigurationKey::from_json(entry))
  }
  let unknown_key = match @schema.opt_array(json, "unknownKey") {
    Some(entries) => {
      let keys : Array[String] = []
      for entry in entries {
        match entry {
          Json::String(value) => keys.push(value)
          _ => raise @schema.WrongType("unknownKey")
        }
      }
      Some(keys)
    }
    None => None
  }
  { configuration_key, unknown_key, }
}

///|
/// The Remote Trigger functional block. OCPP 1.6J puts this request on the
/// wire as `TriggerMessage`; the block name is not the action name.
#derive(Debug, Eq)
pub(all) struct TriggerMessage {
  requested_message : String
}

///|
pub fn TriggerMessage::to_json(self : TriggerMessage) -> Json {
  @schema.obj([("requestedMessage", @schema.text(self.requested_message))])
}

///|
pub fn TriggerMessage::from_json(
  json : Json,
) -> TriggerMessage raise @schema.SchemaError {
  { requested_message: @schema.get_string(json, "requestedMessage"), }
}

///|
#derive(Debug, Eq)
pub(all) struct ChangeConfigurationResponse {
  status : @schema.ConfigurationStatus
}

///|
pub fn ChangeConfigurationResponse::to_json(
  self : ChangeConfigurationResponse,
) -> Json {
  @schema.obj([("status", @schema.text(self.status.code()))])
}

///|
pub fn ChangeConfigurationResponse::from_json(
  json : Json,
) -> ChangeConfigurationResponse raise @schema.SchemaError {
  let status_text = @schema.get_string(json, "status")
  let status = match @schema.configuration_status(status_text) {
    Some(value) => value
    None => raise @schema.UnknownCode(status_text)
  }
  { status, }
}

///|
#derive(Debug, Eq)
pub(all) struct GetDiagnostics {
  location : String?
  retries : Int32?
  retry_interval : Int32?
  start_time : String?
  stop_time : String?
}

///|
pub fn GetDiagnostics::to_json(self : GetDiagnostics) -> Json {
  let fields : Array[(String, Json)] = []
  match self.location {
    Some(value) => fields.push(("location", @schema.text(value)))
    None => ()
  }
  match self.retries {
    Some(value) => fields.push(("retries", @schema.integer(value)))
    None => ()
  }
  match self.retry_interval {
    Some(value) => fields.push(("retryInterval", @schema.integer(value)))
    None => ()
  }
  match self.start_time {
    Some(value) => fields.push(("startTime", @schema.text(value)))
    None => ()
  }
  match self.stop_time {
    Some(value) => fields.push(("stopTime", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn GetDiagnostics::from_json(
  json : Json,
) -> GetDiagnostics raise @schema.SchemaError {
  {
    location: @schema.opt_string(json, "location"),
    retries: @schema.opt_int(json, "retries"),
    retry_interval: @schema.opt_int(json, "retryInterval"),
    start_time: @schema.opt_string(json, "startTime"),
    stop_time: @schema.opt_string(json, "stopTime"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct GetDiagnosticsResponse {
  file_name : String?
}

///|
pub fn GetDiagnosticsResponse::to_json(self : GetDiagnosticsResponse) -> Json {
  let fields : Array[(String, Json)] = []
  match self.file_name {
    Some(value) => fields.push(("fileName", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn GetDiagnosticsResponse::from_json(
  json : Json,
) -> GetDiagnosticsResponse raise @schema.SchemaError {
  { file_name: @schema.opt_string(json, "fileName"), }
}

///|
#derive(Debug, Eq)
pub(all) struct DiagnosticsStatusNotification {
  status : String
}

///|
pub fn DiagnosticsStatusNotification::to_json(
  self : DiagnosticsStatusNotification,
) -> Json {
  @schema.obj([("status", @schema.text(self.status))])
}

///|
pub fn DiagnosticsStatusNotification::from_json(
  json : Json,
) -> DiagnosticsStatusNotification raise @schema.SchemaError {
  { status: @schema.get_string(json, "status"), }
}

///|
#derive(Debug, Eq)
pub(all) struct FirmwareStatusNotification {
  status : String
}

///|
pub fn FirmwareStatusNotification::to_json(
  self : FirmwareStatusNotification,
) -> Json {
  @schema.obj([("status", @schema.text(self.status))])
}

///|
pub fn FirmwareStatusNotification::from_json(
  json : Json,
) -> FirmwareStatusNotification raise @schema.SchemaError {
  { status: @schema.get_string(json, "status"), }
}

///|
#derive(Debug, Eq)
pub(all) struct ChangeAvailability {
  connector_id : Int32
  kind : String
}

///|
pub fn ChangeAvailability::to_json(self : ChangeAvailability) -> Json {
  @schema.obj([
    ("connectorId", @schema.integer(self.connector_id)),
    ("type", @schema.text(self.kind)),
  ])
}

///|
pub fn ChangeAvailability::from_json(
  json : Json,
) -> ChangeAvailability raise @schema.SchemaError {
  {
    connector_id: @schema.get_int(json, "connectorId"),
    kind: @schema.get_string(json, "type"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct ChangeAvailabilityResponse {
  status : String
}

///|
pub fn ChangeAvailabilityResponse::to_json(
  self : ChangeAvailabilityResponse,
) -> Json {
  @schema.obj([("status", @schema.text(self.status))])
}

///|
pub fn ChangeAvailabilityResponse::from_json(
  json : Json,
) -> ChangeAvailabilityResponse raise @schema.SchemaError {
  { status: @schema.get_string(json, "status"), }
}

///|
#derive(Debug, Eq)
pub(all) struct ClearCacheResponse {
  status : String
}

///|
pub fn ClearCacheResponse::to_json(self : ClearCacheResponse) -> Json {
  @schema.obj([("status", @schema.text(self.status))])
}

///|
pub fn ClearCacheResponse::from_json(
  json : Json,
) -> ClearCacheResponse raise @schema.SchemaError {
  { status: @schema.get_string(json, "status"), }
}

///|
#derive(Debug, Eq)
pub(all) struct DataTransfer {
  vendor_id : String
  message_id : String?
  data : String?
}

///|
pub fn DataTransfer::to_json(self : DataTransfer) -> Json {
  let fields : Array[(String, Json)] = [
    ("vendorId", @schema.text(self.vendor_id)),
  ]
  match self.message_id {
    Some(value) => fields.push(("messageId", @schema.text(value)))
    None => ()
  }
  match self.data {
    Some(value) => fields.push(("data", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn DataTransfer::from_json(
  json : Json,
) -> DataTransfer raise @schema.SchemaError {
  {
    vendor_id: @schema.get_string(json, "vendorId"),
    message_id: @schema.opt_string(json, "messageId"),
    data: @schema.opt_string(json, "data"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct DataTransferResponse {
  status : String
  data : String?
}

///|
pub fn DataTransferResponse::to_json(self : DataTransferResponse) -> Json {
  let fields : Array[(String, Json)] = [("status", @schema.text(self.status))]
  match self.data {
    Some(value) => fields.push(("data", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn DataTransferResponse::from_json(
  json : Json,
) -> DataTransferResponse raise @schema.SchemaError {
  {
    status: @schema.get_string(json, "status"),
    data: @schema.opt_string(json, "data"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct UnlockConnector {
  connector_id : Int32
}

///|
pub fn UnlockConnector::to_json(self : UnlockConnector) -> Json {
  @schema.obj([("connectorId", @schema.integer(self.connector_id))])
}

///|
pub fn UnlockConnector::from_json(
  json : Json,
) -> UnlockConnector raise @schema.SchemaError {
  { connector_id: @schema.get_int(json, "connectorId"), }
}

///|
#derive(Debug, Eq)
pub(all) struct UnlockConnectorResponse {
  status : String
}

///|
pub fn UnlockConnectorResponse::to_json(self : UnlockConnectorResponse) -> Json {
  @schema.obj([("status", @schema.text(self.status))])
}

///|
pub fn UnlockConnectorResponse::from_json(
  json : Json,
) -> UnlockConnectorResponse raise @schema.SchemaError {
  { status: @schema.get_string(json, "status"), }
}

///|
#derive(Debug, Eq)
pub(all) struct UpdateFirmware {
  location : String
  retrieve_date : String
  retries : Int32?
  retry_interval : Int32?
}

///|
pub fn UpdateFirmware::to_json(self : UpdateFirmware) -> Json {
  let fields : Array[(String, Json)] = [
    ("location", @schema.text(self.location)),
    ("retrieveDate", @schema.text(self.retrieve_date)),
  ]
  match self.retries {
    Some(value) => fields.push(("retries", @schema.integer(value)))
    None => ()
  }
  match self.retry_interval {
    Some(value) => fields.push(("retryInterval", @schema.integer(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn UpdateFirmware::from_json(
  json : Json,
) -> UpdateFirmware raise @schema.SchemaError {
  {
    location: @schema.get_string(json, "location"),
    retrieve_date: @schema.get_string(json, "retrieveDate"),
    retries: @schema.opt_int(json, "retries"),
    retry_interval: @schema.opt_int(json, "retryInterval"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct GetLocalListVersionResponse {
  list_version : Int32
}

///|
pub fn GetLocalListVersionResponse::to_json(
  self : GetLocalListVersionResponse,
) -> Json {
  @schema.obj([("listVersion", @schema.integer(self.list_version))])
}

///|
pub fn GetLocalListVersionResponse::from_json(
  json : Json,
) -> GetLocalListVersionResponse raise @schema.SchemaError {
  { list_version: @schema.get_int(json, "listVersion"), }
}

///|
#derive(Debug, Eq)
pub(all) struct AuthorizationData {
  id_tag : String
  id_tag_info : IdTagInfo?
}

///|
pub fn AuthorizationData::to_json(self : AuthorizationData) -> Json {
  let fields : Array[(String, Json)] = [("idTag", @schema.text(self.id_tag))]
  match self.id_tag_info {
    Some(value) => fields.push(("idTagInfo", value.to_json()))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn AuthorizationData::from_json(
  json : Json,
) -> AuthorizationData raise @schema.SchemaError {
  {
    id_tag: @schema.get_string(json, "idTag"),
    id_tag_info: match opt_object(json, "idTagInfo") {
      Some(value) => Some(IdTagInfo::from_json(value))
      None => None
    },
  }
}

///|
#derive(Debug, Eq)
pub(all) struct SendLocalList {
  list_version : Int32
  update_type : String
  local_authorization_list : Array[AuthorizationData]?
}

///|
pub fn SendLocalList::to_json(self : SendLocalList) -> Json {
  let fields : Array[(String, Json)] = [
    ("listVersion", @schema.integer(self.list_version)),
    ("updateType", @schema.text(self.update_type)),
  ]
  match self.local_authorization_list {
    Some(list) =>
      fields.push(
        (
          "localAuthorizationList",
          obj_array(list.map(fn(item) { item.to_json() })),
        ),
      )
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn SendLocalList::from_json(
  json : Json,
) -> SendLocalList raise @schema.SchemaError {
  {
    list_version: @schema.get_int(json, "listVersion"),
    update_type: @schema.get_string(json, "updateType"),
    local_authorization_list: match
      @schema.opt_array(json, "localAuthorizationList") {
      Some(items) => Some(authorization_list(items))
      None => None
    },
  }
}

///|
#derive(Debug, Eq)
pub(all) struct SendLocalListResponse {
  status : String
}

///|
pub fn SendLocalListResponse::to_json(self : SendLocalListResponse) -> Json {
  @schema.obj([("status", @schema.text(self.status))])
}

///|
pub fn SendLocalListResponse::from_json(
  json : Json,
) -> SendLocalListResponse raise @schema.SchemaError {
  { status: @schema.get_string(json, "status"), }
}

///|
#derive(Debug, Eq)
pub(all) struct ReserveNow {
  connector_id : Int32
  expiry_date : String
  id_tag : String
  reservation_id : Int32
  parent_id_tag : String?
}

///|
pub fn ReserveNow::to_json(self : ReserveNow) -> Json {
  let fields : Array[(String, Json)] = [
    ("connectorId", @schema.integer(self.connector_id)),
    ("expiryDate", @schema.text(self.expiry_date)),
    ("idTag", @schema.text(self.id_tag)),
    ("reservationId", @schema.integer(self.reservation_id)),
  ]
  match self.parent_id_tag {
    Some(value) => fields.push(("parentIdTag", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn ReserveNow::from_json(
  json : Json,
) -> ReserveNow raise @schema.SchemaError {
  {
    connector_id: @schema.get_int(json, "connectorId"),
    expiry_date: @schema.get_string(json, "expiryDate"),
    id_tag: @schema.get_string(json, "idTag"),
    reservation_id: @schema.get_int(json, "reservationId"),
    parent_id_tag: @schema.opt_string(json, "parentIdTag"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct ReserveNowResponse {
  status : String
}

///|
pub fn ReserveNowResponse::to_json(self : ReserveNowResponse) -> Json {
  @schema.obj([("status", @schema.text(self.status))])
}

///|
pub fn ReserveNowResponse::from_json(
  json : Json,
) -> ReserveNowResponse raise @schema.SchemaError {
  { status: @schema.get_string(json, "status"), }
}

///|
#derive(Debug, Eq)
pub(all) struct CancelReservation {
  reservation_id : Int32
}

///|
pub fn CancelReservation::to_json(self : CancelReservation) -> Json {
  @schema.obj([("reservationId", @schema.integer(self.reservation_id))])
}

///|
pub fn CancelReservation::from_json(
  json : Json,
) -> CancelReservation raise @schema.SchemaError {
  { reservation_id: @schema.get_int(json, "reservationId"), }
}

///|
#derive(Debug, Eq)
pub(all) struct ChargingSchedulePeriod {
  start_period : Int32
  limit : Double
  number_phases : Int32?
}

///|
pub fn ChargingSchedulePeriod::to_json(self : ChargingSchedulePeriod) -> Json {
  let fields : Array[(String, Json)] = [
    ("startPeriod", @schema.integer(self.start_period)),
    ("limit", @schema.number(self.limit)),
  ]
  match self.number_phases {
    Some(value) => fields.push(("numberPhases", @schema.integer(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn ChargingSchedulePeriod::from_json(
  json : Json,
) -> ChargingSchedulePeriod raise @schema.SchemaError {
  {
    start_period: @schema.get_int(json, "startPeriod"),
    limit: @schema.get_double(json, "limit"),
    number_phases: @schema.opt_int(json, "numberPhases"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct ChargingSchedule {
  duration : Int32?
  start_schedule : String?
  charging_rate_unit : String
  charging_schedule_period : Array[ChargingSchedulePeriod]
  min_charging_rate : Double?
}

///|
pub fn ChargingSchedule::to_json(self : ChargingSchedule) -> Json {
  let fields : Array[(String, Json)] = [
    ("chargingRateUnit", @schema.text(self.charging_rate_unit)),
    (
      "chargingSchedulePeriod",
      obj_array(self.charging_schedule_period.map(fn(item) { item.to_json() })),
    ),
  ]
  match self.duration {
    Some(value) => fields.push(("duration", @schema.integer(value)))
    None => ()
  }
  match self.start_schedule {
    Some(value) => fields.push(("startSchedule", @schema.text(value)))
    None => ()
  }
  match self.min_charging_rate {
    Some(value) => fields.push(("minChargingRate", @schema.number(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn ChargingSchedule::from_json(
  json : Json,
) -> ChargingSchedule raise @schema.SchemaError {
  {
    duration: @schema.opt_int(json, "duration"),
    start_schedule: @schema.opt_string(json, "startSchedule"),
    charging_rate_unit: @schema.get_string(json, "chargingRateUnit"),
    charging_schedule_period: schedule_periods(
      @schema.get_array(json, "chargingSchedulePeriod"),
    ),
    min_charging_rate: @schema.opt_double(json, "minChargingRate"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct ChargingProfile {
  charging_profile_id : Int32
  transaction_id : Int32?
  stack_level : Int32
  charging_profile_purpose : String
  charging_profile_kind : String
  recurrency_kind : String?
  valid_from : String?
  valid_to : String?
  charging_schedule : ChargingSchedule
}

///|
pub fn ChargingProfile::to_json(self : ChargingProfile) -> Json {
  let fields : Array[(String, Json)] = [
    ("chargingProfileId", @schema.integer(self.charging_profile_id)),
    ("stackLevel", @schema.integer(self.stack_level)),
    ("chargingProfilePurpose", @schema.text(self.charging_profile_purpose)),
    ("chargingProfileKind", @schema.text(self.charging_profile_kind)),
    ("chargingSchedule", self.charging_schedule.to_json()),
  ]
  match self.transaction_id {
    Some(value) => fields.push(("transactionId", @schema.integer(value)))
    None => ()
  }
  match self.recurrency_kind {
    Some(value) => fields.push(("recurrencyKind", @schema.text(value)))
    None => ()
  }
  match self.valid_from {
    Some(value) => fields.push(("validFrom", @schema.text(value)))
    None => ()
  }
  match self.valid_to {
    Some(value) => fields.push(("validTo", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn ChargingProfile::from_json(
  json : Json,
) -> ChargingProfile raise @schema.SchemaError {
  {
    charging_profile_id: @schema.get_int(json, "chargingProfileId"),
    transaction_id: @schema.opt_int(json, "transactionId"),
    stack_level: @schema.get_int(json, "stackLevel"),
    charging_profile_purpose: @schema.get_string(json, "chargingProfilePurpose"),
    charging_profile_kind: @schema.get_string(json, "chargingProfileKind"),
    recurrency_kind: @schema.opt_string(json, "recurrencyKind"),
    valid_from: @schema.opt_string(json, "validFrom"),
    valid_to: @schema.opt_string(json, "validTo"),
    charging_schedule: ChargingSchedule::from_json(
      @schema.get_object(json, "chargingSchedule"),
    ),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct SetChargingProfile {
  connector_id : Int32
  cs_charging_profiles : ChargingProfile
}

///|
pub fn SetChargingProfile::to_json(self : SetChargingProfile) -> Json {
  @schema.obj([
    ("connectorId", @schema.integer(self.connector_id)),
    ("csChargingProfiles", self.cs_charging_profiles.to_json()),
  ])
}

///|
pub fn SetChargingProfile::from_json(
  json : Json,
) -> SetChargingProfile raise @schema.SchemaError {
  {
    connector_id: @schema.get_int(json, "connectorId"),
    cs_charging_profiles: ChargingProfile::from_json(
      @schema.get_object(json, "csChargingProfiles"),
    ),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct SetChargingProfileResponse {
  status : String
}

///|
pub fn SetChargingProfileResponse::to_json(
  self : SetChargingProfileResponse,
) -> Json {
  @schema.obj([("status", @schema.text(self.status))])
}

///|
pub fn SetChargingProfileResponse::from_json(
  json : Json,
) -> SetChargingProfileResponse raise @schema.SchemaError {
  { status: @schema.get_string(json, "status"), }
}

///|
#derive(Debug, Eq)
pub(all) struct ClearChargingProfile {
  id : Int32?
  connector_id : Int32?
  charging_profile_purpose : String?
  stack_level : Int32?
}

///|
pub fn ClearChargingProfile::to_json(self : ClearChargingProfile) -> Json {
  let fields : Array[(String, Json)] = []
  match self.id {
    Some(value) => fields.push(("id", @schema.integer(value)))
    None => ()
  }
  match self.connector_id {
    Some(value) => fields.push(("connectorId", @schema.integer(value)))
    None => ()
  }
  match self.charging_profile_purpose {
    Some(value) => fields.push(("chargingProfilePurpose", @schema.text(value)))
    None => ()
  }
  match self.stack_level {
    Some(value) => fields.push(("stackLevel", @schema.integer(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn ClearChargingProfile::from_json(
  json : Json,
) -> ClearChargingProfile raise @schema.SchemaError {
  {
    id: @schema.opt_int(json, "id"),
    connector_id: @schema.opt_int(json, "connectorId"),
    charging_profile_purpose: @schema.opt_string(json, "chargingProfilePurpose"),
    stack_level: @schema.opt_int(json, "stackLevel"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct ClearChargingProfileResponse {
  status : String
}

///|
pub fn ClearChargingProfileResponse::to_json(
  self : ClearChargingProfileResponse,
) -> Json {
  @schema.obj([("status", @schema.text(self.status))])
}

///|
pub fn ClearChargingProfileResponse::from_json(
  json : Json,
) -> ClearChargingProfileResponse raise @schema.SchemaError {
  { status: @schema.get_string(json, "status"), }
}

///|
#derive(Debug, Eq)
pub(all) struct GetCompositeSchedule {
  connector_id : Int32
  duration : Int32
  charging_rate_unit : String?
}

///|
pub fn GetCompositeSchedule::to_json(self : GetCompositeSchedule) -> Json {
  let fields : Array[(String, Json)] = [
    ("connectorId", @schema.integer(self.connector_id)),
    ("duration", @schema.integer(self.duration)),
  ]
  match self.charging_rate_unit {
    Some(value) => fields.push(("chargingRateUnit", @schema.text(value)))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn GetCompositeSchedule::from_json(
  json : Json,
) -> GetCompositeSchedule raise @schema.SchemaError {
  {
    connector_id: @schema.get_int(json, "connectorId"),
    duration: @schema.get_int(json, "duration"),
    charging_rate_unit: @schema.opt_string(json, "chargingRateUnit"),
  }
}

///|
#derive(Debug, Eq)
pub(all) struct GetCompositeScheduleResponse {
  status : String
  charging_schedule : ChargingSchedule?
}

///|
pub fn GetCompositeScheduleResponse::to_json(
  self : GetCompositeScheduleResponse,
) -> Json {
  let fields : Array[(String, Json)] = [("status", @schema.text(self.status))]
  match self.charging_schedule {
    Some(value) => fields.push(("chargingSchedule", value.to_json()))
    None => ()
  }
  @schema.obj(fields)
}

///|
pub fn GetCompositeScheduleResponse::from_json(
  json : Json,
) -> GetCompositeScheduleResponse raise @schema.SchemaError {
  {
    status: @schema.get_string(json, "status"),
    charging_schedule: match opt_object(json, "chargingSchedule") {
      Some(value) => Some(ChargingSchedule::from_json(value))
      None => None
    },
  }
}

///|
fn obj_array(items : Array[Json]) -> Json {
  Json::array(items)
}

///|
fn opt_object(json : Json, key : String) -> Json? {
  let fields = @schema.object_of(json) catch { _ => return None }
  fields.get(key)
}

///|
#derive(Debug, Eq)
pub(all) struct CancelReservationResponse {
  status : String
}

///|
pub fn CancelReservationResponse::to_json(
  self : CancelReservationResponse,
) -> Json {
  @schema.obj([("status", @schema.text(self.status))])
}

///|
pub fn CancelReservationResponse::from_json(
  json : Json,
) -> CancelReservationResponse raise @schema.SchemaError {
  { status: @schema.get_string(json, "status"), }
}

///|
fn authorization_list(
  items : Array[Json],
) -> Array[AuthorizationData] raise @schema.SchemaError {
  let result : Array[AuthorizationData] = []
  for item in items {
    result.push(AuthorizationData::from_json(item))
  }
  result
}

///|
fn schedule_periods(
  items : Array[Json],
) -> Array[ChargingSchedulePeriod] raise @schema.SchemaError {
  let result : Array[ChargingSchedulePeriod] = []
  for item in items {
    result.push(ChargingSchedulePeriod::from_json(item))
  }
  result
}
