# ZChat 协议总览（逆向笔记）

本文档基于 2026-12-20 抓取的官方前端脚本 `reference/zchat.min.js` 与客户端实现整理。官方前端未压缩代码路径为：

- `https://zchat.appdoge.cn/assets/js/zchat.min.js`（约 283 KB）
- `https://zchat.appdoge.cn/assets/manifest.json`

ZChat 不是 REST 风格接口，而是**单入口 action 分发**：

```text
POST https://zchat.appdoge.cn/
Content-Type: application/x-www-form-urlencoded
Origin: https://zchat.appdoge.cn
Referer: https://zchat.appdoge.cn/
X-Requested-With: XMLHttpRequest
Cookie: PHPSESSID=...（ZeroID 登录后由浏览器/客户端保存）

action=<动作名>&csrf_token=<CSRF_TOKEN>&<参数...>
```

统一响应（JSON）：

```json
{
  "success": true,
  "msg": "可选提示文本",
  "data": {}
}
```

- `success` 可能是布尔值，也可能字符串 `"true"` / `"false"`，客户端做了兼容判断。
- 认证失效时常见 `msg` 包含“未登录 / 登录已过期 / 请先登录 / 重新登录”等，客户端将其视为会话过期并回到登录页。
- 部分操作会在失败时返回 `data.need_points`（积分不足）或 `data.balance`（积分余额）。
- 官方前端对部分 action 做了 20 秒防重复提交锁（`_ajaxLock`），客户端不需要模拟但可用于理解接口行为。

---

## 1. 认证流程（ZeroID SSO）

### 1.1 登录

1. 打开登录页：`GET https://zeroid.appdoge.cn/?app=zchat`
2. 从 HTML 中解析隐藏字段 `csrf`（`<input name="csrf" value="...">`）。
3. 提交登录：

```text
POST https://zeroid.appdoge.cn/index.php
form_action=login
csrf=<页面 csrf>
app=zchat
username=<用户名或邮箱>
password=<密码>
remember=1   （可选）
```

4. 登录成功响应 HTML 中可解析 `var CSRF_TOKEN = "..."`，该 token 用于后续 ZChat action 的 `csrf_token`。
5. 此时 Cookie（`PHPSESSID` 等）已在客户端 Cookie 存储中；调用：

```text
action=get_initial_data&csrf_token=<CSRF_TOKEN>
```

6. 官方页面在未登录访问 `https://zchat.appdoge.cn/` 时会 302 跳转到 `https://zeroid.appdoge.cn/?app=zchat`。
7. 客户端需要保存 Cookie（在线模式）以便重启后恢复登录；恢复流程是先带 Cookie 访问 `https://zchat.appdoge.cn/`，从返回 HTML 解析 `CSRF_TOKEN`，再调用 `get_initial_data`。

### 1.2 注册 / 忘记密码直达

ZeroID 页面支持通过 `view` 参数直接打开对应视图（已实测）：

- 注册：`https://zeroid.appdoge.cn/?app=zchat&view=register`
- 忘记密码：`https://zeroid.appdoge.cn/?app=zchat&view=forgot`

页面会设置：

```js
window.ZC_INIT_VIEW = "register" | "forgot";
window.ZC_SSO_QUERY = "app=zchat";
```

注册成功或重置密码成功后，页面会跳转：

```text
index.php?regname=<用户名>&app=zchat
index.php?loginid=<邮箱>&app=zchat
```

`app=zchat` 会保留，方便后续 SSO 回跳。客户端只需用 `openURL:` 打开上述直达地址，不需要在网页里再点「注册 / 忘记密码？」。

---

## 2. 初始数据 `get_initial_data`

客户端登录/恢复/刷新联系人后都会调用 `get_initial_data`。`data` 中主要字段（客户端实际使用的字段）：

| 字段 | 类型 | 说明 |
|---|---|---|
| `uid` | string/number | 当前用户 ID |
| `username` | string | 当前用户名 |
| `userAvatar` | string | 当前用户头像路径（通常是 `storage/...`） |
| `officialUid` | number/string | 官方账号 ID，缺省官方前端按 2 处理 |
| `officialName` | string | 官方账号名字，例如「巨信ZChat」 |
| `officialAvatar` | string | 官方账号头像 |
| `wsUrl` | string | WebSocket 地址，例如 `wss://zchat.appdoge.cn:9060/ws` |
| `wsToken` | string | WebSocket token |
| `initialLastPrivateMsgId` | number | 初始私聊最新消息 ID |
| `initialLastGroupMsgId` | number | 初始群聊最新消息 ID |
| `friends` | array | 好友列表，元素含 `id`, `username`, `remark`, `avatar` |
| `myGroups` | array | 我的群列表，元素含 `id`, `group_name`, `avatar`, `member_count`, `role`, `announcement` 等 |
| `privateLastMsgs` | object | 按 friend id 索引的最后一条消息预览 |
| `privateLastTimes` | object | 按 friend id 索引的最后时间 |
| `groupLastMsgs` | object | 按群 id 索引的最后一条消息预览 |
| `groupLastTimes` | object | 按群 id 索引的最后时间 |
| `unreadCounts` | object | 未读数：`private_<id>`、`group_<id>` |
| `groupMembersMap` | object | 群成员缓存：`{ "<group_id>": [ { user_id, user_info: {username, avatar}, role } ] }` |
| `discoverSites` | array | 发现站点（客户端未实现） |
| `dogeBalance` | number | Z 积分（客户端仅展示提示，不处理余额） |

其他字段（网页端使用、客户端尚未移植）：`groupRec` / `groupRecUntil` / `groupAllowAllJoin` / `groupSearchable` / `groupBanned`、`pinnedChats`、`mutedChats`、`site`、`email`、`invisible`、`searchable`、`carePushes`、`checkin*`、`appStore*` 等。

### 会话键约定

- 私聊：使用对方的原始 `userID` 作为会话键。
- 群聊：使用 `group_<群ID>` 作为会话键。
- 客户端代码中：`ZCGroupChatKey` / `ZCIsGroupChatKey` / `ZCChatIDFromKey`。

---

## 3. 消息接口

### 3.1 拉取私聊消息 `get_private_msgs`

```text
action=get_private_msgs
csrf_token=<token>
friend_id=<对方用户ID>

可选：
mark_read=1             // 标记已读
last_id=<消息ID>
direction=before        // 向上翻页
```

`data` 为消息数组（也可能直接是数组，客户端按数组处理）。消息对象字段：

| 字段 | 说明 |
|---|---|
| `id` | 消息 ID（数字） |
| `sender_id` | 发送者 ID |
| `receiver_id` | 接收者 ID（私聊） |
| `sender_name` | 发送者昵称 |
| `sender_avatar` | 发送者头像（可能缺省，客户端会按好友/群成员缓存回填） |
| `content` | 文本内容或图片/语音 URL |
| `image_url` | 兼容图片字段（部分接口可能用此字段代替 `content`） |
| `msg_type` | `text` / `image` / `voice` / `system` 等 |
| `created_at` | 服务器时间字符串（客户端按 `yyyy-MM-dd HH:mm:ss`、UTC+8 解析） |
| `is_recalled` | 是否已撤回（数字/布尔） |

### 3.2 拉取群聊消息 `get_group_msgs`

```text
action=get_group_msgs
csrf_token=<token>
group_id=<群ID>
mark_read=1
// 或分页：
last_id=<消息ID>
direction=before
```

消息对象同上，群消息还有 `group_id`，`receiver_id` 通常无意义或为空。

### 3.3 标记已读 `mark_read`

```text
action=mark_read
chat_type=private|group
chat_id=<用户ID或群ID>
```

### 3.4 发送消息（WebSocket）

文字和图片消息不走 HTTP，而是 WebSocket 发送：

```json
// 私聊
{"type":"send_private","receiver_id":12345,"msg_type":"text","content":"hello","client_seq":1}

// 群聊
{"type":"send_group","group_id":2001,"msg_type":"text","content":"hello","client_seq":1}
```

- `client_seq` 为客户端自增序号，用于 `ack` 匹配。
- 图片先上传接口拿到 URL，再发送 `msg_type:"image", content:"<url>"`。
- 失败/断线时官方前端会把 `send_private` / `send_group` 放入本地队列（最多 200 条），重连后重发。

### 3.5 图片上传与发送

接口（表单 urlencoded，不是 multipart）：

```text
action=upload_private_image
csrf_token=<token>
receiver_id=<对方ID>
image_data=data:image/jpeg;base64,<base64>

action=upload_group_image
csrf_token=<token>
group_id=<群ID>
image_data=data:image/jpeg;base64,<base64>
```

成功响应：

```json
{"success":true,"data":{"url":"storage/chat_images/xxxx.jpg"}}
```

之后通过 WebSocket 发送 `msg_type:"image"`，`content` 为返回的 `url`。显示时：

- 相对路径 `storage/...` 需要拼成 `https://zchat.appdoge.cn/storage/...`
- 网页端聊天图片缩略图通常使用 `<name>_thumb.<ext>`；头像不要用 `_thumb`（会模糊）

### 3.6 撤回 / 举报 / 语音

官方前端还支持：

- 撤回（服务器 WebSocket `recall` 事件、消息 `is_recalled`）
- 举报 `report_message`
- 语音消息：官方前端上传语音文件（FormData，`action`=`upload_private_voice`/`upload_group_voice`、`csrf_token`、`duration`、`audio_file`）后通过 WebSocket 发送 `msg_type:"voice"`，`content` 为 `{"url":"storage/voice/...","duration":N}` 字符串；客户端已实现录音上传发送与接收后的气泡播放（点击气泡播放/停止）。

---

## 4. 头像与用户名

### 4.1 头像上传（multipart/form-data）

官方前端 `uploadAvatarXhr`：

```text
POST https://zchat.appdoge.cn/
Content-Type: multipart/form-data
FormData:
  action=upload_avatar 或 upload_group_avatar
  csrf_token=<token>          （可选）
  group_id=<群ID>             （group avatar 时需要）
  avatar=<文件，字段名固定为 avatar>
```

成功响应：

```json
{"success":true,"data":{"avatar_url":"storage/avatars/xxxx.jpg"}}
```

- 原生客户端使用 multipart 上传，文件名 `avatar.jpg`，MIME `image/jpeg`。
- 头像路径规则：只接受相对 `storage/...` 路径（网页 `avUrl()` 会拒绝协议和 `//`）；客户端统一用 `ZCImageLoader` 拼接 `https://zchat.appdoge.cn/`。
- 当前用户头像来自 `get_initial_data` 的 `userAvatar`；群头像来自 `myGroups[].avatar`；好友头像来自 `friends[].avatar`；消息头像优先 `sender_avatar`，缺省回填好友或 `groupMembersMap`。

### 4.2 修改用户名 `update_username`

```text
action=update_username
csrf_token=<token>
username=<新用户名>
```

规则（官方前端）：

- 长度 3-15
- 仅允许中文、英文字母、数字、下划线
- 可能与 Z 积分消耗相关（`data.balance` / `data.need_points`）

成功响应 `success` 后更新本地 `APP.username` 和群成员缓存中的自己的名字。

---

## 5. 好友与群聊管理接口

### 5.1 搜索

`global_search`

```text
action=global_search
keyword=<关键字>
```

响应 `data`：

```json
{
  "users": [{"id":..., "username":"...", "avatar":"...", "is_friend":0/1, "remark":"..."}],
  "groups": [{"id":..., "group_name":"...", "avatar":"...", "member_count":12, "is_member":0/1}]
}
```

### 5.2 好友

| 操作 | action | 参数 | 说明 |
|---|---|---|---|
| 添加好友 | `add_friend` | `friend_id`, `message`（可选验证消息） | 可能直接返回 `data.friend`；否则进入请求流程 |
| 删除好友 | `delete_friend` | `friend_id` | 成功后本地移除好友及会话 |
| 修改备注 | `set_friend_remark` | `friend_id`, `remark` | 空字符串表示清空备注，显示回用户名 |

### 5.3 请求通知

`get_notifications` 无参数，返回：

```json
{
  "data": {
    "friend_requests": [ { "id": 1, "username": "...", "avatar": "...", "message": "..." } ],
    "join_requests": [ { "id": 2, "user_id": 123, "username": "...", "avatar": "...", "group_name": "...", "message": "..." } ]
  }
}
```

处理：

- `accept_friend` / `reject_friend`：`request_id`
- `accept_join` / `reject_join`：`request_id`
- 成功后建议重新拉取 `get_initial_data` 同步好友/群列表

### 5.4 群成员与群管理

| 操作 | action | 参数 |
|---|---|---|
| 获取群成员 | `get_group_members` | `group_id` |
| 创建群聊 | `request_create_group` | `group_name` |
| 申请加群 | `join_group` | `group_id`, `message` |
| 发现群聊 | `get_discover_groups` | `offset`, `limit` |
| 修改群名 | `rename_group` | `group_id`, `group_name` |
| 群公告 | `set_announcement` | `group_id`, `announcement` |
| 移除成员 | `remove_member` | `group_id`, `target_id` |
| 设置管理员 | `set_admin` | `group_id`, `target_id`, `type: add|remove` |
| 退出群聊 | `leave_group` | `group_id` |
| 解散群聊 | `disband_group` | `group_id` |
| 群推荐/搜索设置 | `set_group_recommend`, `set_group_searchable`, `toggle_allow_all_join`, `cancel_group_recommend` | 见 `API-Actions.md` |
| 群邀请 | 通过消息卡片 | 特殊 JSON `__zchat_group_invite: 1`（gid/name/avatar/members/from/from_name） |

`get_group_members` 返回：

```json
{
  "data": {
    "members": [
      {"user_id": 123, "user_info": {"username": "...", "avatar": "..."}, "role": "owner|admin|member"}
    ]
  }
}
```

权限：群主可改群名、群头像、公告、设/取消管理员、移除成员、解散；管理员可改公告、移除成员；普通成员可退群。服务器会做最终权限校验，客户端按 `role` 隐藏/显示入口。

### 5.5 积分提示

以下操作在官方网页中可能消耗 Z 积分：`request_create_group`、`rename_group`、`update_username`、`set_invisible`、`set_group_recommend` 等。失败时响应可能包含 `data.need_points`；客户端应把 `msg` 或“积分不足”提示展示给用户。

---

## 6. 在线状态 `get_online_status`

```text
action=get_online_status
user_ids=123,456,789
```

响应 `data.statuses` 按用户 ID 索引，含 `online`、`invisible`、`last_active`。客户端用 `online` 且非 `invisible` 判断在线。

---

## 7. 其他官方网页能力（尚未移植）

从 `zchat.min.js` 中可以确认网页端还有以下 action（详见 `API-Actions.md`）：

- 设备管理：`list_devices`、`kick_device`
- 积分/签到：`checkin`、`get_point_history`、`redeem_code`、`get_action_prices`、`claim_newbie_gift`、`dismiss_newbie_gift`
- 隐私：`set_invisible`、`set_searchable`
- 消息设置：`toggle_pin_chat`、`toggle_mute_chat`、`chat_delete_request`、`chat_delete_confirm`
- 特别关心：`consume_care_push`、`extend_care_pushes`
- 网页推送（Web Push）：`push_config`、`push_subscribe`、`push_unsubscribe`、`push_set_mute`（基于浏览器 Push API，与原生 APNs 无关）
- 巨博：`jubo_list`、`jubo_post`、`jubo_delete`
- 小程序：`miniapps_list`、`miniapp_detail`、`miniapp_touch`、`miniapp_delete`、`miniapp_report`
- 其他：`report_message`、`refresh_ws_token`、`logout`

这些能力均可在后续版本按同样协议扩展；客户端当前只实现了消息、好友、群聊、头像、用户名、发现群聊等核心部分。

---

## 8. 错误与提示约定

- 认证类错误字符串：未登录 / 登录已过期 / 请先登录 / 重新登录 / session 相关。
- 服务器错误：`success:false` + `msg`。
- 积分不足：`data.need_points`。
- 客户端统一用 `NSLocalizedDescriptionKey` 包装成 `NSError`，弹窗显示 `error.localizedDescription`。
