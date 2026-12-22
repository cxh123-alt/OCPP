// The charge point side of a 1.6J conversation. Every method returns the exact
// text that would go on the WebSocket, which keeps the state machine usable
// from a CLI, a test, or a real transport without changes.

///|
#derive(Debug, Eq)
pub(all) struct Session {
  cp : ChargePoint
  mut clock : @schema.ClockTime
  // Call id of a StartTransaction that is still waiting for the central
  // system's transactionId. The transaction is not live until it arrives.
  mut pending_start : String?
}

///|
pub fn Session::new(cp : ChargePoint, clock : @schema.ClockTime) -> Session {
  { cp, clock, pending_start: None, }
}

///|
fn Session::now(self : Session) -> String {
  self.clock.iso()
}

///|
pub fn Session::boot_frame(self : Session) -> String {
  call_frame16(
    self,
    @ocpp16.Request::BootNotification({
      charge_point_model: self.cp.model,
      charge_point_vendor: self.cp.vendor,
      charge_point_serial_number: Some(self.cp.id),
      firmware_version: Some("1.0.0"),
      iccid: None,
      imsi: None,
      meter_serial_number: None,
      meter_type: None,
    }),
  )
}

///|
pub fn Session::heartbeat_frame(self : Session) -> String {
  call_frame16(self, @ocpp16.Request::Heartbeat)
}

///|
pub fn Session::authorize_frame(self : Session, tag : String) -> String {
  self.cp.cache_tag(tag)
  call_frame16(self, @ocpp16.Request::Authorize({ id_tag: tag, }))
}

///|
pub fn Session::status_frame(self : Session) -> String {
  call_frame16(
    self,
    @ocpp16.Request::StatusNotification({
      connector_id: 1,
      error_code: "NoError",
      status: self.cp.connector,
      timestamp: Some(self.now()),
    }),
  )
}

///|
pub fn Session::start_frame(self : Session, tag : String) -> String {
  self.start_call(tag)
}

///|
/// Send StartTransaction and remember its call id. The transaction id is
/// assigned by the central system in the CALLRESULT, never picked locally.
fn Session::start_call(self : Session, tag : String) -> String {
  let id = self.cp.message_id()
  if !self.cp.is_charging() {
    self.cp.transaction_16 = None
    self.cp.connector = @schema.ConnectorStatus::Preparing
  }
  self.pending_start = Some(id)
  let request = @ocpp16.Request::StartTransaction({
    connector_id: 1,
    id_tag: tag,
    meter_start: self.cp.meter_wh,
    reservation_id: None,
    timestamp: self.now(),
  })
  @wire.encode(
    @wire.Frame::Call({
      id,
      action: request.action(),
      payload: request.to_json(),
    }),
  )
}

///|
pub fn Session::meter_frame(
  self : Session,
  wh : Int32,
  seconds : Int32,
) -> String {
  self.cp.add_energy(wh)
  self.clock = self.clock.advance(seconds)
  let value = (self.cp.meter_wh.to_double() / 1000.0).to_string()
  let sample : @ocpp16.MeterValue = {
    timestamp: self.now(),
    sampled_value: [
      {
        value,
        measurand: Some("Energy.Active.Import.Register"),
        context: Some("Sample.Periodic"),
        format: None,
        unit: Some("kWh"),
      },
    ],
  }
  self.cp.record_meter_value(sample)
  call_frame16(
    self,
    @ocpp16.Request::MeterValues({
      connector_id: 1,
      transaction_id: self.cp.transaction_16,
      meter_value: [sample],
    }),
  )
}

///|
pub fn Session::stop_frame(
  self : Session,
  reason : String,
  seconds : Int32,
) -> String {
  self.cp.end_transaction()
  self.clock = self.clock.advance(seconds)
  let transaction_id = match self.cp.transaction_16 {
    Some(value) => value
    None => 0
  }
  let samples = self.cp.transaction_data()
  call_frame16(
    self,
    @ocpp16.Request::StopTransaction({
      transaction_id,
      meter_stop: self.cp.meter_wh,
      timestamp: self.now(),
      reason: Some(reason),
      transaction_data: if samples.length() > 0 {
        Some(samples)
      } else {
        None
      },
    }),
  )
}

///|
pub fn Session::firmware_status_frame(
  self : Session,
  status : String,
) -> String {
  self.cp.set_firmware_status(status)
  call_frame16(self, @ocpp16.Request::FirmwareStatusNotification({ status, }))
}

///|
pub fn Session::diagnostics_status_frame(
  self : Session,
  status : String,
) -> String {
  self.cp.set_diagnostics_status(status)
  call_frame16(
    self,
    @ocpp16.Request::DiagnosticsStatusNotification({ status, }),
  )
}

///|
/// React to a central-system call or to the result of a call the station sent.
/// Returns the frames to send back. For a rejected or unmatched response the
/// array is empty; a StartTransaction result applies the central's
/// transactionId to the charge point state.
pub fn Session::handle(self : Session, text : String) -> Array[String] {
  let frame = @wire.parse(text) catch { _ => return [] }
  match frame {
    @wire.Frame::Call(call) => self.reply(call)
    @wire.Frame::Result(result) => {
      self.accept_start_result(result)
      []
    }
    @wire.Frame::Failure(failure) => {
      self.drop_pending_start(failure.id)
      []
    }
  }
}

///|
fn Session::drop_pending_start(self : Session, id : String) -> Unit {
  match self.pending_start {
    Some(pending) => if pending == id { self.pending_start = None }
    None => ()
  }
}

///|
fn Session::accept_start_result(
  self : Session,
  result : @wire.CallResult,
) -> Unit {
  let matches = match self.pending_start {
    Some(pending) => pending == result.id
    None => false
  }
  if !matches {
    return
  }
  self.pending_start = None
  let response = @ocpp16.StartTransactionResponse::from_json(result.payload) catch {
    _ => return
  }
  // A Reset / UnlockConnector / ChangeAvailability(Inoperative) may have
  // reset the connector while we waited; a late Accepted result must not
  // drag an already-reset charge point back into Charging.
  let still_preparing = self.cp.connector == @schema.ConnectorStatus::Preparing
  match response.id_tag_info.status {
    @schema.AuthorizationStatus::Accepted =>
      if still_preparing {
        self.cp.begin_transaction(response.transaction_id)
      }
    _ =>
      if still_preparing {
        self.cp.connector = @schema.ConnectorStatus::Available
      }
  }
}

///|
fn Session::reply(self : Session, call : @wire.Call) -> Array[String] {
  match call.action {
    "RemoteStartTransaction" => {
      let request = @ocpp16.RemoteStartTransaction::from_json(call.payload) catch {
        _ => return []
      }
      let connector_ok = match request.connector_id {
        Some(id) => id == 0 || id == 1
        None => true
      }
      let accepted = request.id_tag.length() > 0 &&
        connector_ok &&
        !self.cp.is_charging() &&
        self.pending_start is None
      let payload : @ocpp16.RequestStatusResponse = {
        status: if accepted {
          @schema.RequestStatus::Accepted
        } else {
          @schema.RequestStatus::Rejected
        },
      }
      let answer = result_frame(call.id, payload.to_json())
      if accepted {
        // Remote start is only a request: send StartTransaction and wait for
        // the central system to assign the transactionId in its result.
        [answer, self.start_call(request.id_tag)]
      } else {
        [answer]
      }
    }
    "RemoteStopTransaction" => {
      let request = @ocpp16.RemoteStopTransaction::from_json(call.payload) catch {
        _ => return []
      }
      let accepted = match self.cp.transaction_16 {
        Some(id) => id == request.transaction_id && self.cp.is_charging()
        None => false
      }
      if accepted {
        self.cp.end_transaction()
      }
      let payload : @ocpp16.RequestStatusResponse = {
        status: if accepted {
          @schema.RequestStatus::Accepted
        } else {
          @schema.RequestStatus::Rejected
        },
      }
      [result_frame(call.id, payload.to_json())]
    }
    "Reset" => {
      self.cp.reset()
      let payload : @ocpp16.RequestStatusResponse = {
        status: @schema.RequestStatus::Accepted,
      }
      [result_frame(call.id, payload.to_json())]
    }
    "ChangeConfiguration" => {
      let request = @ocpp16.ChangeConfiguration::from_json(call.payload) catch {
        _ => return []
      }
      let status = match self.cp.set_config(request.key, request.value) {
        "Accepted" => @schema.ConfigurationStatus::Accepted
        "NotSupported" => @schema.ConfigurationStatus::NotSupported
        _ => @schema.ConfigurationStatus::Rejected
      }
      let payload : @ocpp16.ChangeConfigurationResponse = { status, }
      [result_frame(call.id, payload.to_json())]
    }
    "GetConfiguration" => {
      let request = @ocpp16.GetConfiguration::from_json(call.payload) catch {
        _ => return []
      }
      let all = self.cp.config()
      let keys : Array[@ocpp16.ConfigurationKey] = []
      let unknown : Array[String] = []
      match request.keys {
        Some(wanted) =>
          for key in wanted {
            let mut found = false
            for item in all {
              if item.0 == key {
                found = true
                keys.push({
                  key,
                  is_readonly: self.cp.is_readonly(key),
                  value: Some(item.1),
                })
              }
            }
            if !found {
              unknown.push(key)
            }
          }
        None =>
          for item in all {
            keys.push({
              key: item.0,
              is_readonly: self.cp.is_readonly(item.0),
              value: Some(item.1),
            })
          }
      }
      let payload : @ocpp16.GetConfigurationResponse = {
        configuration_key: keys,
        unknown_key: if unknown.length() > 0 {
          Some(unknown)
        } else {
          None
        },
      }
      [result_frame(call.id, payload.to_json())]
    }
    "TriggerMessage" => {
      let request = @ocpp16.TriggerMessage::from_json(call.payload) catch {
        _ => return []
      }
      self.cp.trigger(request.requested_message)
      let payload : @ocpp16.RequestStatusResponse = {
        status: @schema.RequestStatus::Accepted,
      }
      [result_frame(call.id, payload.to_json())]
    }
    "ChangeAvailability" => {
      let request = @ocpp16.ChangeAvailability::from_json(call.payload) catch {
        _ => return []
      }
      let status = if request.connector_id == 0 || request.connector_id == 1 {
        self.cp.set_available(request.kind == "Operative")
        "Accepted"
      } else {
        "Rejected"
      }
      let payload : @ocpp16.ChangeAvailabilityResponse = { status, }
      [result_frame(call.id, payload.to_json())]
    }
    "ClearCache" => {
      self.cp.clear_cache()
      let payload : @ocpp16.ClearCacheResponse = { status: "Accepted", }
      [result_frame(call.id, payload.to_json())]
    }
    "DataTransfer" => {
      let request = @ocpp16.DataTransfer::from_json(call.payload) catch {
        _ => return []
      }
      let status = self.cp.data_transfer(request.vendor_id, request.message_id)
      let payload : @ocpp16.DataTransferResponse = { status, data: None, }
      [result_frame(call.id, payload.to_json())]
    }
    "UnlockConnector" => {
      let request = @ocpp16.UnlockConnector::from_json(call.payload) catch {
        _ => return []
      }
      let status = if request.connector_id == 0 || request.connector_id == 1 {
        self.cp.unlock()
        "Unlocked"
      } else {
        "NotSupported"
      }
      let payload : @ocpp16.UnlockConnectorResponse = { status, }
      [result_frame(call.id, payload.to_json())]
    }
    "UpdateFirmware" => {
      let request = @ocpp16.UpdateFirmware::from_json(call.payload) catch {
        _ => return []
      }
      self.cp.store_firmware(
        request.location,
        request.retrieve_date,
        request.retries,
        request.retry_interval,
      )
      [result_frame(call.id, @schema.empty())]
    }
    "GetLocalListVersion" => {
      let payload : @ocpp16.GetLocalListVersionResponse = {
        list_version: self.cp.local_list_version(),
      }
      [result_frame(call.id, payload.to_json())]
    }
    "SendLocalList" => {
      let request = @ocpp16.SendLocalList::from_json(call.payload) catch {
        _ => return []
      }
      let entries : Array[(String, Bool)] = []
      match request.local_authorization_list {
        Some(items) =>
          for item in items {
            entries.push((item.id_tag, item.id_tag_info is Some(_)))
          }
        None => ()
      }
      let status = self.cp.apply_local_list(
        request.list_version,
        entries,
        request.update_type,
      )
      let payload : @ocpp16.SendLocalListResponse = { status, }
      [result_frame(call.id, payload.to_json())]
    }
    "ReserveNow" => {
      let request = @ocpp16.ReserveNow::from_json(call.payload) catch {
        _ => return []
      }
      ignore(self.cp.release_expired(self.now()))
      let status = self.cp.reserve(
        request.reservation_id,
        request.expiry_date,
        request.connector_id,
      )
      let payload : @ocpp16.ReserveNowResponse = { status, }
      [result_frame(call.id, payload.to_json())]
    }
    "CancelReservation" => {
      let request = @ocpp16.CancelReservation::from_json(call.payload) catch {
        _ => return []
      }
      let accepted = self.cp.cancel_reservation(request.reservation_id)
      let payload : @ocpp16.CancelReservationResponse = {
        status: if accepted {
          "Accepted"
        } else {
          "Rejected"
        },
      }
      [result_frame(call.id, payload.to_json())]
    }
    "SetChargingProfile" => {
      let request = @ocpp16.SetChargingProfile::from_json(call.payload) catch {
        _ => return []
      }
      self.cp.set_profile(request.connector_id, request.cs_charging_profiles)
      let payload : @ocpp16.SetChargingProfileResponse = { status: "Accepted", }
      [result_frame(call.id, payload.to_json())]
    }
    "ClearChargingProfile" => {
      let request = @ocpp16.ClearChargingProfile::from_json(call.payload) catch {
        _ => return []
      }
      let removed = self.cp.clear_profiles(
        request.id,
        request.connector_id,
        request.charging_profile_purpose,
        request.stack_level,
      )
      let payload : @ocpp16.ClearChargingProfileResponse = {
        status: if removed > 0 {
          "Accepted"
        } else {
          "Unknown"
        },
      }
      [result_frame(call.id, payload.to_json())]
    }
    "GetCompositeSchedule" => {
      let request = @ocpp16.GetCompositeSchedule::from_json(call.payload) catch {
        _ => return []
      }
      let schedule = self.cp.composite_schedule_with_unit(
        request.connector_id,
        self.now(),
        request.duration,
        request.charging_rate_unit,
      )
      let payload : @ocpp16.GetCompositeScheduleResponse = {
        status: match schedule {
          Some(_) => "Accepted"
          None => "Rejected"
        },
        charging_schedule: schedule,
      }
      [result_frame(call.id, payload.to_json())]
    }
    "GetDiagnostics" => {
      let request = @ocpp16.GetDiagnostics::from_json(call.payload) catch {
        _ => return []
      }
      self.cp.store_diagnostics(
        request.location,
        request.retries,
        request.retry_interval,
        request.start_time,
        request.stop_time,
      )
      let payload : @ocpp16.GetDiagnosticsResponse = {
        file_name: match request.location {
          Some(_) => Some("diag-20261107.log")
          None => None
        },
      }
      [result_frame(call.id, payload.to_json())]
    }
    _ => [error_frame(call.id, @wire.NOT_SUPPORTED, "action not supported")]
  }
}
