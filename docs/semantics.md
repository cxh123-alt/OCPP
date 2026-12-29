# 六功能块语义与宿主职责

OCPP 的 28 条消息只规定报文形状，不规定业务语义。本文说明每个功能块在库内的语义边界，以及必须由宿主（桩固件或运营平台）承担的部分。符合性目标是「1.6J 六功能块协议语义 + 本文列出的边界」。

## Core

| 语义 | 库负责 | 宿主负责 |
|---|---|---|
| 启动与心跳 | 编码 BootNotification/Heartbeat，记录启动次数 | 设备序列号、固件版本、心跳间隔策略 |
| 鉴权 | 传输 idTag，解析 idTagInfo，缓存通过的 tag | 真正查黑白名单、下发授权结果 |
| 交易 | 交易号取后台 `StartTransaction` 响应（`Accepted` 后写入并进入 `Charging`），维护 transactionId、meterStart/meterStop、状态迁移；`RemoteStartTransaction` 只回执并发起 `StartTransaction`，不预置本地交易号；RemoteStop 校验 transactionId 与当前交易；`MeterValues`/`StopTransaction` 沿用后台交易号；StopTransaction 携带 transactionData（交易期内 `record_meter_value` 记下的 MeterValues） | 计量表读数、交易持久化 |
| 状态通知 | 生成 StatusNotification，记录连接器状态 | 连接器硬件状态采集 |
| 配置 | 保存 ChangeConfiguration 写入（只读键回 Rejected），GetConfiguration 按 key 返回并标记 readonly，ClearCache 清鉴权缓存 | 配置项对硬件的实际生效 |
| 可用性 | ChangeAvailability/UnlockConnector 校验 connectorId（0/1 有效，其他回 Rejected/NotSupported），Reset 清交易与连接器状态 | 连接器硬件动作 |
| 厂商透传 | 登记 vendorId 与 messageId；未登记 vendor 回 `UnknownVendorId`，未登记 message 回 `UnknownMessageId` | 执行具体厂商逻辑 |

## Firmware Management

| 语义 | 库负责 | 宿主负责 |
|---|---|---|
| 诊断 | 编码 GetDiagnostics/DiagnosticsStatusNotification，保存 location/retries/retryInterval/startTime/stopTime，维护诊断状态 | 生成诊断文件、上传 |
| 固件 | 保存 location/retrieveDate/retries/retryInterval，维护固件状态并生成 FirmwareStatusNotification | 下载、校验、刷写、回滚 |

## Local Auth List

| 语义 | 库负责 | 宿主负责 |
|---|---|---|
| 名单同步 | Full 替换名单；Differential 按 idTag 增删；版本不大于当前时回 `VersionMismatch` | 名单持久化 |
| 凭证状态 | 每个条目保留完整 `IdTagInfo`（`status` 与 `expiryDate`），不塌缩成裸标签；Differential 重复 idTag 时原位替换（如 `Accepted` → `Blocked`、延长 `expiryDate` 立即生效）；无 `idTagInfo` 的条目删除该凭证 | 按返回的鉴权状态做放行/拒绝决策 |
| 鉴权查询 | `authorization_for(idTag)` 返回该凭证的 `IdTagInfo?`（未在名单内为 `None`），供宿主据 `status`（`Accepted`/`Blocked`/`Expired`/...）与有效期判定 | 在插枪/启动前调用该查询完成鉴权 |
| 版本查询 | 返回当前 listVersion | — |

## Reservation

| 语义 | 库负责 | 宿主负责 |
|---|---|---|
| 预约登记 | 同一连接器最多一条预约；连接器 `Charging`/`Preparing`/`Finishing` → `Occupied`，`Unavailable` → `Unavailable`，`Faulted` → `Faulted`；`ReserveNow` 先清理过期预约 | 周期调用 `release_expired`、插枪时核对 idTag |
| 过期判定 | `release_expired` 把时间戳解析为 epoch 后比较，`Z` 与 `±HH:MM` 混用也按同一时刻判断；无法解析的值一律保留，不误删预约 | 传入合法的 ISO 8601 时间戳 |
| 取消 | 按 reservationId 删除；不存在时返回 `Rejected` | 通知用户、释放资源 |

**输入输出案例：连接器已占用**

```json
[2,"r1","ReserveNow",{"connectorId":1,"expiryDate":"2026-11-07T07:00:00Z","idTag":"TAG-9","reservationId":9}]
[3,"r1",{"status":"Occupied"}]
```

当前桩模型只建模一个连接器（`connectorId = 1`）；其他 `connectorId` 共用同一连接器状态，多连接器桩需要宿主在接入层拆分。

## Remote Trigger

| 语义 | 库负责 | 宿主负责 |
|---|---|---|
| 触发 | 编码 TriggerMessage（Remote Trigger 功能块的动作名），记录 requestedMessage，回执 Accepted | 执行实际动作（如上报 MeterValues） |

## Smart Charging

曲线按 `chargingProfilePurpose` 分工：

1. **ChargePointMaxProfile**（连接器 0）是整桩上限；同一 purpose 内取 `stackLevel` 最高者。同一「连接器 + purpose + stackLevel」重复 `SetChargingProfile`（如整桩上限 16 A 改为 10 A）时，后设曲线替换前设曲线，更新立即在 composite 中生效。
2. **TxProfile** 覆盖 **TxDefaultProfile**：TxProfile 只在与当前 `transactionId` 一致（或未指定 transactionId）时参与；两者各自取最高 `stackLevel`。
3. 每个时间段先把限值换算成**每相电流**：A 值直接使用；W 值除以（电压 × `numberPhases`，缺省 3 相）。再取 **min(整桩每相上限, 交易每相电流)**，只有一侧时取该侧；单相 32 A 不能突破三相 16 A 的每相上限。
4. 输出保留所选曲线的 `chargingRateUnit` 与 `numberPhases`；`GetCompositeSchedule` 指定 `chargingRateUnit` 时按该单位输出；时间戳支持 `Z` 与 `±HH:MM` 偏移；没有任何可用曲线时回 `Rejected` 且不附带 `schedule`。
5. 时间段按 `validFrom`/`validTo`、`chargingSchedule.duration`、`chargingSchedulePeriod.startPeriod` 切分；`startPeriod` 是相对曲线起点（`startSchedule`，无则 `validFrom`，再缺省则窗口起点）的偏移，换算成查询窗口内的时间点后切段。高层到期后该段回落到仍有效的低层。`validFrom` 落在查询窗口内部时同样产生切点；没有 `startSchedule` 时，`duration` 从 `validFrom`（再缺省则从窗口起点）起算，到期即停止覆盖；整桩曲线（连接器 0）的边界也参与切分。首个 `startPeriod` 大于 0 时，曲线起点到首段之间的空窗（尚无任何 period 限值）同样回落到低层曲线，不会把该时段错误地当成「无覆盖」而丢弃。
6. `chargingProfileKind = Recurring` 时按 `recurrencyKind`（Daily/Weekly）从 `startSchedule` 循环展开：查询窗口跨周期时，每个周期的起点、`duration` 终点和每段的 `startPeriod` 都换算成窗口内的时间点并按周期重复，`duration` 限制每个周期内的有效段，段外回落到低层曲线。
7. 有效每相电流低于 `minChargingRate` 时该时段输出 0（暂停充电），不把限值抬高到最小速率，也不突破交易曲线的最大值。参与组合的每条曲线（整桩上限与交易曲线）声明的 `minChargingRate` 都生效，取最严格的一条；同一计划内只有低于下限的时段暂停，其余时段照常输出。

| 语义 | 库负责 | 宿主负责 |
|---|---|---|
| 曲线存储 | 按连接器与 purpose 保存多条 ChargingProfile | 曲线持久化 |
| 跨用途组合 | 按上面 1–4 统一到 W 后取 min，输出单位/相数来自所选曲线 | 把限值应用到充电机；按现场电压调用 set_voltage |
| 有效期与时段 | 按第 5 条切段并处理到期回落 | — |
| 周期重展 | 按第 6 条逐周期重复输出（Daily 86400 s / Weekly 604800 s） | — |
| 最小速率 | 按第 7 条对低于下限的时段输出 0，其余时段照常输出 | 按 0 停止该时段的充电 |
| 清理 | 按 id/connector/purpose/stackLevel 过滤删除；没有匹配项时回 `Unknown` | 重新计算实际输出 |

**输入输出案例：整桩上限与交易曲线冲突（相数参与换算）**

整桩上限 16 A 三相、交易曲线 32 A：

```json
[2,"p1","SetChargingProfile",{"connectorId":0,"csChargingProfiles":{"chargingProfileId":1,"stackLevel":0,"chargingProfilePurpose":"ChargePointMaxProfile","chargingProfileKind":"Absolute","chargingSchedule":{"chargingRateUnit":"A","chargingSchedulePeriod":[{"startPeriod":0,"limit":16.0,"numberPhases":3}]}}}]
[3,"p1",{"status":"Accepted"}]
[2,"p2","SetChargingProfile",{"connectorId":1,"csChargingProfiles":{"chargingProfileId":2,"stackLevel":0,"chargingProfilePurpose":"TxProfile","chargingProfileKind":"Absolute","chargingSchedule":{"chargingRateUnit":"A","chargingSchedulePeriod":[{"startPeriod":0,"limit":32.0,"numberPhases":3}]}}}]
[3,"p2",{"status":"Accepted"}]
[2,"p3","GetCompositeSchedule",{"connectorId":1,"duration":3600}]
[3,"p3",{"status":"Accepted","chargingSchedule":{"chargingRateUnit":"A","chargingSchedulePeriod":[{"startPeriod":0,"limit":16,"numberPhases":3}],"duration":3600,"startSchedule":"2026-11-07T05:00:00Z"}}]
```

| 整桩上限（230 V/相） | 交易曲线 | composite | 依据 |
|---|---|---|---|
| 16 A × 3 相 = 11040 W | 32 A × 3 相 = 22080 W | 16 A × 3 相 | 取 min，整桩上限生效 |
| 16 A × 3 相 | 32 A × 1 相 | 16 A × 1 相 | 单相 32 A 超过每相 16 A 上限，取每相 min |
| 16 A × 3 相 = 11040 W | 10 A × 3 相 = 6900 W | 10 A × 3 相 | 交易曲线更低 |
| 16 A × 3 相 | 无 TxProfile，TxDefault 20 A × 3 相 | 16 A × 3 相 | TxDefault 作为交易约束，取 min |
| 10 A × 3 相 | 4 A × 3 相，minChargingRate 6 A | 0（暂停） | 4 A 低于最小速率，暂停而不是抬高到 6 A |

**输入输出案例：高层到期回落**

高层带 `validTo`，低层长期有效；`duration = 7200`：

| 时间段 | composite | 原因 |
|---|---|---|
| 05:00–06:00 | 10.0 A | 高层 stackLevel 1 有效 |
| 06:00–07:00 | 16.0 A | 高层过期，回落到低层 |

**输入输出案例：Recurring 日曲线展开与部分时段暂停**

日曲线每日 05:00 起 900 s 限 10 A、再 900 s 限 4 A（`minChargingRate` 6 A），其余时间由 16 A 的 `TxDefaultProfile` 兜底；查询 2026-11-07T05:00:00Z 起 90000 s：

| startPeriod | limit | 说明 |
|---|---|---|
| 0 | 10.0 | 05:00–05:15 第一段 |
| 900 | 0.0 | 4 A 低于 6 A，暂停 |
| 1800 | 16.0 | 周期内有效段结束，回落 |
| 86400 | 10.0 | 次日 05:00 周期重展 |
| 87300 | 0.0 | 次日暂停段 |
| 88200 | 16.0 | 次日回落 |

## 明确不在库内的部分

- 不在库内计算实际充电功率、三相硬件分配、同层曲线合并与持久化；
- 不在库内做插枪核对与预约超时释放；
- 不在库内做名单持久化与鉴权决策（库保存凭证状态并暴露 `authorization_for`，放行/拒绝由宿主决定）；
- 不在库内做固件下载、校验与刷写。

这些由宿主实现；库只保证报文、状态与上述已声明的语义。
