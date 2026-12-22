# 请求响应关联与交易推进

本文说明两件容易在评审里被问到的职责：一次调用由谁配对响应，一段充电交易由谁推进状态。

## 请求与响应的关联

OCPP 的每条报文都是 JSON-RPC 的 CALL，带一个 `callId`；响应必须原样带回同一个 `callId`。库把这件事拆成三层：

| 层 | 负责 | 不负责 |
|---|---|---|
| `wire` | 编码/解码 `callId`，按数组长度校验 CALL / CALLRESULT / CALLERROR | 不保存已发出的调用 |
| `transport` | 方向信箱传递字符串；`Correlator` 保存未完成调用 | 不解析业务字段 |
| `station` / `central` | 收到请求后就地生成响应；收到响应时交给 `Correlator` 判定 | 不自己实现超时定时器 |

`Correlator` 的接口（`transport/pending.mbt`）：

```moonbit
let table = Correlator::new()
table.expect("17", "BootNotification", now, 30)   // 发出调用时登记
table.accept("17", now + 10)                       // 收到响应时配对，成功即删除
table.expired(now + 31)                            // 超时清理，返回过期的 callId
```

后台侧已经接好，`command16` 会自动登记，响应回来时由 `resolve_reply` 配对：

```moonbit
let call = central.command16(@ocpp16.Reset({ kind: @schema.Soft }))
// 传输层写 call，桩回 CALLRESULT
central.resolve_reply(reply)      // Some("cs-1")，重复或超时则为 None
central.pending_count()           // 仍未应答的调用数
```

约定：

- `callId` 由发送方的连接持有者生成，同一条连接内唯一；
- 响应到达时用 `accept` 配对；未知 id、重复响应、已过期 id 一律不进入业务分发；
- 超时由调用方提供时钟，`expired` 只做判断和清理，不启动线程；
- 配对失败不会伪造结果，仍由业务侧返回标准 CALLERROR。

## 交易反馈的推进

### 1.6J

交易状态由桩侧推进，后台侧校验并分配交易号：

```
StartTransaction(connectorId, idTag, meterStart, timestamp)
  → CS 返回 transactionId
MeterValues(connectorId, transactionId, meterValue...)
  → 携带同一 transactionId，CS 按交易号归档
StopTransaction(transactionId, meterStop, timestamp)
  → CS 返回 idTagInfo，交易结束
StatusNotification(connectorId, status, errorCode)
  → 连接器状态回到 Available / Faulted
```

- 桩侧 `Session::start_frame` 只发送 `StartTransaction` 并记住该 CALL 的 `callId`，不会自行指定交易号；`Session::handle` 收到匹配的 CALLRESULT 后解析 `StartTransactionResponse`，只有 `idTagInfo.status = Accepted` 时才用其中的 `transactionId` 调用 `begin_transaction` 进入 `Charging`；被拒绝的响应不建交易并回到 `Available`；
- `RemoteStartTransaction` 被接受时只回执 `Accepted` 并发出 `StartTransaction`（`Session::handle` 返回两帧：CALLRESULT 与 StartTransaction CALL），不预置任何本地交易号，随后同样以后台响应为准；
- 后台侧 `central` 在 `StartTransaction` 时分配交易号并计数，在 `StopTransaction` 时按交易号归档；
- `MeterValues` 与 `StopTransaction` 的 `transactionId` 都来自桩侧保存的后台交易号；`RemoteStopTransaction` 按同一个后台交易号校验当前交易，接受后进入 `Finishing`，`stop_frame` 携带该交易号。

2.0.1 的 `TransactionEvent` 交易模型随代码一起归档到 `archive/ocpp-2.0.1` 分支，不在 master 上。


## 关于「复用」

仓库里的「复用」指**同一套协议层在不同场景复用**：同一个 `wire`、`ocpp16`、`station` 包可以用于桩固件、运营平台、边缘网关和测试工具。

**没有**声称「中断的充电会话在重连后自动恢复」。断线重连、离线队列、交易续传属于传输与业务层，当前不在库内；需要这些能力的调用方要在 `Correlator` 之上自行实现，文档不把它算作已实现能力。
