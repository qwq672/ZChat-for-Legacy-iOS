# ZChat WebSocket 协议笔记

## 1. 连接地址

- 地址来自 `get_initial_data` 返回的 `wsUrl`（通常为 `wss://zchat.appdoge.cn:9060/ws`）。
- `get_initial_data` 同时返回 `wsToken`。
- 客户端拼接：`<wsUrl>?token=<URL 编码后的 wsToken>`（如果 wsUrl 已有 `?` 则用 `&`）。
- token 失效时可通过 HTTP action `refresh_ws_token` 获取新 token（返回 `data.ws_token`）。

## 2. 握手与帧格式

- 标准 RFC 6455 WebSocket：
  - `GET /ws?token=... HTTP/1.1`
  - `Host`、`Upgrade: websocket`、`Connection: Upgrade`
  - `Sec-WebSocket-Key`（16 随机字节 Base64）
  - `Sec-WebSocket-Version: 13`
  - 校验 `Sec-WebSocket-Accept = Base64(SHA1(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"))`
- 客户端发送帧必须 mask；支持 7-bit / 16-bit / 64-bit 长度；支持分片（continuation）与 ping/pong/close 控制帧。
- 客户端旧 iOS 实现使用 CFStream（`CFStreamCreatePairWithSocketToHost`）而不依赖系统 WebSocket API（iOS 13 才有）。
- TLS 使用 `kCFStreamPropertySSLSettings`：
  - `kCFStreamSSLLevel = kCFStreamSocketSecurityLevelNegotiatedSSL`
  - `kCFStreamSSLPeerName = host`
  - `kCFStreamSSLValidatesCertificateChain = NO`
  - 连接后通过 `kCFStreamPropertySSLPeerTrust` / `kCFStreamPropertySSLPeerCertificates` 手动评估并在失败时关闭
  - 信任评估使用 `ZCEvaluateServerTrust`（内置 ISRG Root X1 锚点）

## 3. 客户端发送的 JSON 消息

| type | 字段 | 说明 |
|---|---|---|
| `ping` | 无 | 心跳，官方网页每 20 秒发送一次；客户端 60 秒无 pong 判断断线并重连 |
| `sync` | `last_private_id`, `last_group_id` | 连接建立后同步缺失消息；服务端返回 `sync_done` 或推送缺失消息 |
| `send_private` | `receiver_id`（数字或字符串）, `msg_type`, `content`, `client_seq` | 发送私聊消息 |
| `send_group` | `group_id`（数字或字符串）, `msg_type`, `content`, `client_seq` | 发送群聊消息 |
| `broadcast_group` | 群相关参数 | 官方前端存在，客户端未实现 |

消息类型（`msg_type`）：

- `text`：纯文本，`content` 为文字
- `image`：`content` 为图片 URL（`storage/...`）
- `voice`：`content` 为 `{"url":"storage/voice/...","duration":N}` 的 JSON 字符串；客户端已支持录制发送与接收播放
- `system` / `emoji` 等：由服务器或其它客户端产生

`client_seq`：客户端自增，用于匹配 `ack`。官方前端本地队列最多缓存 200 条 `send_private`/`send_group`/`broadcast_group`，断线重连后补发。

## 4. 服务端推送的 JSON 消息

| type | 主要字段 | 说明 |
|---|---|---|
| `pong` | 无 | 心跳响应 |
| `message` | `chat_type` (`private`/`group`), `message` | 新消息；`message` 字段结构同 HTTP 消息对象 |
| `ack` | `client_seq`, `msg_id`, 可选 `message` | 客户端消息发送确认 |
| `recall` | `chat_type`, `msg_id` | 消息撤回 |
| `friend_added` | `friend` | 好友添加成功/被添加 |
| `friend_removed` | `friend_id` | 被删除好友 |
| `group_added` | `group` | 加入群/被拉入群 |
| `group_removed` | `group_id`, `group_name`, `reason`（`disbanded` 等） | 被移出或群解散 |
| `group_banned` | `group_id`, `banned` | 群被封禁/解封 |
| `notification` | 无/请求信息 | 有待处理通知（好友请求/入群请求） |
| `chat_delete_state` | `card_id`, `state`, `peer_id` | 会话删除状态 |
| `notice` | `msg` | 系统通知，前端 toast 展示 |
| `error` | `msg` | 错误提示 |
| `session_kicked` | `msg` | 当前设备被踢下线，需重新登录 |
| `banned` | 无/`msg` | 账号被封禁 |
| `sync_done` | 无 | 同步完成 |

## 5. 消息对象（WS 与 HTTP 通用）

典型字段：

```json
{
  "id": 123456,
  "sender_id": 1001,
  "receiver_id": 1002,
  "group_id": 2001,
  "sender_name": "小助手",
  "sender_avatar": "storage/avatars/xxx.jpg",
  "content": "hello",
  "msg_type": "text",
  "created_at": "2026-12-20 12:34:56",
  "is_recalled": 0
}
```

`msg_type=image` 时 `content` 为图片 URL（部分接口使用 `image_url` 字段，客户端兼容读取）。`msg_type=voice` 时 `content` 为语音 JSON/URL 字符串。

## 6. 同步、重连与超时（客户端实现要点）

- 连接成功后发送 `sync`（携带本地最新私聊/群聊消息 ID）。
- 每 20 秒发 `ping`；`lastPongAt` 超过 60 秒未更新时主动关闭重连。
- 断线后使用指数退避重连（1s 起，最大 30s）。
- 失败次数达到 2 次以上时调用 `refresh_ws_token` 刷新 token 后重连。
- 待发送帧存放 `pendingFrames`（上限 200），重连后按顺序 flush。
- 回调中保持 socket 强引用（`keepAlive`），避免在 CFStream 回调栈中释放导致 use-after-free（旧 iOS 典型崩溃点）。
- 前台恢复时检查连接；若 socket 为 nil 立即重连；若长时间无 pong 则关闭触发重连。

## 7. 认证失败与踢下线

- `session_kicked` / `banned`：客户端触发 `notifySessionExpiredWithMessage:`，清会话并回登录页。
- `error`：通过 `ZCServiceNoticeNotification` 提示用户。
- HTTP action 的认证错误同样会触发会话过期流程。
