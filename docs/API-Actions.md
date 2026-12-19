# ZChat 官方前端 action 清单

从 `https://zchat.appdoge.cn/assets/js/zchat.min.js` 中提取的全部 `ajaxPost` action（共 59 个），以及通过独立 XHR/FormData 上传的 4 个头像/图片接口。更完整的调用片段见 `reference/actions.json`，原始代码见 `reference/zchat.min.js`。

所有请求统一为：

```text
POST https://zchat.appdoge.cn/
Content-Type: application/x-www-form-urlencoded
action=<name>&csrf_token=<CSRF_TOKEN>&<params...>
```

## 认证与基础数据

| action | 已知参数 | 用途 / 说明 |
|---|---|---|
| `get_initial_data` | 无 | 获取当前用户、好友、群、未读、WS 地址/token、官方账号、积分等初始数据 |
| `refresh_ws_token` | 无 | 刷新 WebSocket token（返回 `data.ws_token`） |
| `logout` | 无 | 退出登录，返回 `data.logout_url` |
| `get_notifications` | 无 | 获取好友请求 `friend_requests` 与入群请求 `join_requests` |

## 消息

| action | 已知参数 | 用途 / 说明 |
|---|---|---|
| `get_private_msgs` | `friend_id`, `mark_read=1` 或 `last_id`+`direction=before` | 拉取私聊历史 / 标记已读 |
| `get_group_msgs` | `group_id`, `mark_read=1` 或 `last_id`+`direction=before` | 拉取群聊历史 / 标记已读 |
| `mark_read` | `chat_type: private\|group`, `chat_id` | 标记会话已读 |
| `upload_private_image` | `receiver_id`, `image_data=data:image/...;base64,...` | 私聊图片上传（urlencoded），返回 `data.url` |
| `upload_group_image` | `group_id`, `image_data=data:image/...;base64,...` | 群聊图片上传（urlencoded），返回 `data.url` |
| `report_message` | 消息相关参数（见原始脚本） | 举报消息 |
| `chat_delete_request` | 会话相关参数 | 请求删除会话/聊天记录 |
| `chat_delete_confirm` | 会话相关参数 | 确认删除会话/聊天记录 |
| `toggle_pin_chat` | 会话标识 | 置顶/取消置顶会话（本地/服务端状态） |
| `toggle_mute_chat` | 会话标识 | 免打扰开关 |
| `upload_avatar` | multipart：`avatar` 文件 | 上传个人头像，返回 `data.avatar_url` |
| `upload_group_avatar` | multipart：`avatar` 文件 + `group_id` | 上传群头像，返回 `data.avatar_url` |

## 好友

| action | 已知参数 | 用途 / 说明 |
|---|---|---|
| `global_search` | `keyword` | 全局搜索用户与群聊，返回 `data.users`、`data.groups` |
| `add_friend` | `friend_id`, `message` | 发送好友请求/直接添加 |
| `delete_friend` | `friend_id` | 删除好友 |
| `set_friend_remark` | `friend_id`, `remark` | 修改好友备注名 |
| `accept_friend` | `request_id` | 同意好友请求 |
| `reject_friend` | `request_id` | 拒绝好友请求 |

## 群聊

| action | 已知参数 | 用途 / 说明 |
|---|---|---|
| `get_group_members` | `group_id` | 获取群成员列表（含 role / user_info） |
| `request_create_group` | `group_name` | 创建群聊（可能消耗 Z 积分） |
| `join_group` | `group_id`, `message` | 申请加入群聊 |
| `get_discover_groups` | `offset`, `limit` | 获取可发现群聊列表 |
| `group_invite_accept` | 邀请相关参数 | 接受群邀请 |
| `accept_join` | `request_id` | 同意入群申请 |
| `reject_join` | `request_id` | 拒绝入群申请 |
| `rename_group` | `group_id`, `group_name` | 修改群名称（可能消耗积分） |
| `set_announcement` | `group_id`, `announcement` | 修改群公告 |
| `remove_member` | `group_id`, `target_id` | 移除群成员 |
| `set_admin` | `group_id`, `target_id`, `type: add\|remove` | 设置/取消管理员 |
| `leave_group` | `group_id` | 退出群聊 |
| `disband_group` | `group_id` | 解散群聊 |
| `set_group_recommend` | 群相关参数 | 群推荐设置 |
| `set_group_searchable` | 群相关参数 | 群可搜索设置 |
| `cancel_group_recommend` | 群相关参数 | 取消群推荐 |
| `toggle_allow_all_join` | 群相关参数 | 允许所有人加入开关 |

> 群邀请在官方前端是发送特殊消息卡片实现的：消息内容为包含 `"__zchat_group_invite": 1` 的 JSON（字段：`gid`, `name`, `avatar`, `members`, `from`, `from_name`, `at`）。

## 在线状态与用户

| action | 已知参数 | 用途 / 说明 |
|---|---|---|
| `get_online_status` | `user_ids`（逗号分隔） | 查询在线/隐身/最后活跃时间 |
| `update_username` | `username` | 修改用户名（3-15 位中文/英文/数字/下划线，可能消耗积分） |
| `set_invisible` | 开关参数 | 隐身模式 |
| `set_searchable` | 开关参数 | 是否可被搜索 |

## Z 积分 / 签到 / 商城

| action | 已知参数 | 用途 / 说明 |
|---|---|---|
| `checkin` | 无 | 每日签到 |
| `get_point_history` | 无 | 积分记录 |
| `get_action_prices` | 无 | 各操作所需积分价格 |
| `redeem_code` | 兑换码 | 兑换码兑换积分/道具 |
| `claim_newbie_gift` | 无 | 领取新人礼包 |
| `dismiss_newbie_gift` | 无 | 忽略新人礼包 |
| `consume_care_push` | 无 | 消耗特别关心推送次数 |
| `extend_care_pushes` | 无 | 增加特别关心推送次数（消耗积分） |

## 设备管理

| action | 已知参数 | 用途 / 说明 |
|---|---|---|
| `list_devices` | 无 | 已登录设备列表 |
| `kick_device` | `device_id`, `password` | 下线指定设备（需要账号密码确认） |

## 巨博（Jubo）

| action | 已知参数 | 用途 / 说明 |
|---|---|---|
| `jubo_list` | `before_id`（可选，分页游标） | 获取巨博列表 |
| `jubo_post` | `content`（文本） | 发布巨博 |
| `jubo_delete` | `id`（动态 ID） | 删除巨博 |

### 已确认的请求 / 响应细节（来自官方前端脚本）

- `jubo_list`：首次加载不带 `before_id`；加载更早动态时传当前列表中最小 `id` 作为 `before_id`。
  返回 `data.hasMore`（是否还有更多）与 `data.items[]`。每条 item 字段：
  - `id`：动态数字 ID（同时用作分页游标和删除参数）
  - `name` / `avatar`：发布者昵称与头像
  - `content`：文本内容
  - `images`：图片 URL 数组（可为空）
  - `created_at`：Unix 秒级时间戳
  - `mine`：是否为当前用户发布（客户端据此显示「删除」）
- `jubo_post`：仅提交 `content` 文本；官方网页端没有巨博图片上传接口，故客户端也只发布文字。
- `jubo_delete`：提交 `id`，成功标志为顶层 `success`。
- 所有 action 均通过 `POST /` form 表单提交，附带 `action` 与 `csrf_token`；客户端已复用通用 `postAction` 通道。

## 小程序

| action | 已知参数 | 用途 / 说明 |
|---|---|---|
| `miniapps_list` | 无 | 小程序列表 |
| `miniapp_detail` | 小程序 ID | 小程序详情 |
| `miniapp_touch` | 小程序 ID | 记录使用/点击 |
| `miniapp_delete` | 小程序 ID | 删除小程序记录 |
| `miniapp_report` | 小程序 ID / 原因 | 举报小程序 |

## 网页推送（Web Push，非 APNs）

| action | 已知参数 | 用途 / 说明 |
|---|---|---|
| `push_config` | 无 | 获取 Web Push 公钥 `data.public_key` |
| `push_subscribe` | `endpoint`, `p256dh`, `auth`, `muted` | 订阅浏览器推送 |
| `push_unsubscribe` | 订阅信息 | 取消浏览器推送订阅 |
| `push_set_mute` | 开关 | 设置推送静音 |

> 这些是标准 Web Push 协议，依赖浏览器 Service Worker / PushManager，无法直接用于旧 iOS 原生 APNs。

## 独立的 XHR / FormData 上传（不属于 ajaxPost 锁）

- `upload_avatar`：FormData 字段 `action`, `csrf_token`, `avatar`；响应 `data.avatar_url`
- `upload_group_avatar`：额外字段 `group_id`
- `upload_private_image`：urlencoded，`image_data` 为 data URL
- `upload_group_image`：同上

## 官方前端规范摘要

- `success` 字段可能是布尔或字符串，需兼容。
- `msg` 为提示信息，失败时直接展示。
- 积分不足时常见 `data.need_points` 与 `data.balance`。
- 大部分 action 响应结构为 `{success, msg, data}`；列表数据通常在 `data` 里，部分接口直接返回数组。
- 时间格式：`yyyy-MM-dd HH:mm:ss`（东八区）。
