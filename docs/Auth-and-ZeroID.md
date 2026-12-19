# ZeroID 认证与 ZChat 登录流程

## 1. 域名与入口

| 用途 | 地址 |
|---|---|
| ZeroID 登录/注册/找回密码 | `https://zeroid.appdoge.cn/?app=zchat` |
| ZeroID 登录提交 | `https://zeroid.appdoge.cn/index.php` |
| ZChat 主站 | `https://zchat.appdoge.cn/` |
| ZChat WebSocket | `wss://zchat.appdoge.cn:9060/ws`（由 `get_initial_data` 的 `wsUrl` 下发） |

未登录访问 `https://zchat.appdoge.cn/` 返回 `302` 到 `https://zeroid.appdoge.cn/?app=zchat`。

## 2. 登录页 HTML 结构要点

GET `https://zeroid.appdoge.cn/?app=zchat` 返回的 HTML 中：

- 登录表单：`<form method="post" action="index.php">`
- 隐藏字段：`<input type="hidden" name="form_action" value="login">`
- CSRF 隐藏字段：`<input type="hidden" name="csrf" value="...">`
- 页面内联脚本含 CSRF：

```js
window.ZC_CSRF = "...";
window.ZC_FLASH_ERR = "";
window.ZC_INIT_VIEW = "";
window.ZC_SSO_QUERY = "app=zchat";
```

- 登录/注册/忘记密码三个视图在同一页面中切换：`zcViewLogin`、`zcViewReg`、`zcViewForgot`。
- 通过 `?view=register` 或 `?view=forgot` 打开时，服务器把 `ZC_INIT_VIEW` 填成对应值，前端加载后自动 `showAuthView()`。

## 3. 登录步骤（客户端实现）

1. `GET https://zeroid.appdoge.cn/?app=zchat`
   - 自定义证书校验：`ZCEvaluateServerTrust`（内置 ISRG Root X1 DER 作为锚点，允许系统锚点）。
2. 从返回 HTML 用正则提取 `<input ... name="csrf" ... value="...">`；也兼容属性顺序反过来的写法。
3. `POST https://zeroid.appdoge.cn/index.php`
   - `form_action=login`
   - `csrf=<页面 csrf>`
   - `app=zchat`
   - `username=<ZeroID 用户名或邮箱>`
   - `password=<密码>`
   - `remember=1`（可选，客户端“记住登录状态（21 天）”开启时）
   - Headers：`Origin: https://zeroid.appdoge.cn`，`Referer: https://zeroid.appdoge.cn/?app=zchat`
4. 从登录响应 HTML 提取 `var CSRF_TOKEN = "..."`。
   - 如果提取不到，客户端返回“登录失败，请检查账号和密码”。
5. 调用 `get_initial_data`（POST `https://zchat.appdoge.cn/`，带 `action=get_initial_data`、`csrf_token` 和 Cookie）。
6. 保存 Cookie（`NSHTTPCookieStorage` → `NSUserDefaults`），保存用户名/uid/mode；建立 WebSocket 与轮询。

## 4. 恢复登录（自动登录）

1. 启动时从 `NSUserDefaults` 读取保存的 Cookie 属性数组，恢复到 `NSHTTPCookieStorage`。
2. `GET https://zchat.appdoge.cn/`（带 Cookie，允许重定向）：
   - 如果返回 HTML 中没有 `CSRF_TOKEN`，视为登录过期。
   - 正常情况下页面与 ZeroID 登录页结构类似，内联 `var CSRF_TOKEN = "..."`。
3. 用该 token 调 `get_initial_data`。
4. 应用初始数据、保存 Cookie、建立 WebSocket。

> 这正是 iOS 5 登录闪退修复的关键：在线登录第一次请求 HTTPS 时如果证书校验里调用了 iOS 6 才有的 `SecTrustSetPolicies`，会在登录完成前崩溃，从而表现为“登录后闪退且不保存登录信息”。

## 5. 注册与忘记密码直达

登录页右侧/下方按钮可以直接用 `UIApplication openURL:` 打开：

- 注册：`https://zeroid.appdoge.cn/?app=zchat&view=register`
- 忘记密码：`https://zeroid.appdoge.cn/?app=zchat&view=forgot`

ZeroID 页面会自动切换视图，不需要在网页里再点击「注册」「忘记密码？」：

- 注册成功后跳转：`index.php?regname=<用户名>&app=zchat`
- 重置密码成功后跳转：`index.php?loginid=<邮箱>&app=zchat`
- `app=zchat` 保证 SSO 参数不丢失；用户回到原生客户端后直接登录即可。

## 6. Cookie 与请求头

- `Origin: https://zchat.appdoge.cn`
- `Referer: https://zchat.appdoge.cn/`
- `X-Requested-With: XMLHttpRequest`
- `Accept: application/json, text/javascript, */*; q=0.01`
- `Content-Type: application/x-www-form-urlencoded; charset=UTF-8`（普通 action）
- multipart 上传时使用 `multipart/form-data; boundary=...`

Cookie 存储策略：

- 客户端登录后会把 `appdoge.cn` 域下的 Cookie 属性序列化保存（仅保留 `NSString`/`NSNumber`/`NSDate`/`NSData` 值，`NSURL` 转字符串）。
- 恢复时使用 `NSHTTPCookie cookieWithProperties:` 重建并写回 `NSHTTPCookieStorage`。
- 退出登录或会话过期时清除 Cookie 和 `NSUserDefaults` 中的会话键。

## 7. 会话过期判定

客户端把以下 `msg` 视为认证失败：

- 未登录
- 登录已过期
- 请先登录
- 重新登录
- 包含 `session`

处理：
- 停止定时器、关闭 WebSocket、`loggedIn = NO`
- 发送 `ZCServiceSessionDidExpireNotification`
- `ZCChatClient` 清理会话、清 Cookie，通知界面回登录页并提示

## 8. 离线演示模式

离线模式不访问网络：

- `ZCMockService` 保存昵称、生成 `offline_<hash>` 用户 ID
- 预置联系人：小助手（1001）、测试好友（1002）、阿明（1003）、zzz（1004，未加好友）、巨信ZChat（1005，官方演示账号）、旧设备交流群（group_2001）
- 支持本地消息、图片路径、头像路径、备注、好友增删、群成员折叠/管理、建群、搜索、反馈等模拟
- 离线模式数据保存在 `NSUserDefaults` 和本地 `ZCStore`，重启可恢复
