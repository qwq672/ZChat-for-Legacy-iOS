# 逆向与实现笔记

## 1. 资料来源与方法

1. 官方网页入口 `https://zchat.appdoge.cn/` 未登录会 302 到 ZeroID 登录页 `https://zeroid.appdoge.cn/?app=zchat`。
2. 从 ZeroID 页面 HTML 和内联脚本确认登录/注册/找回密码流程与 CSRF 字段。
3. 从公开静态资源获取：
   - `https://zchat.appdoge.cn/assets/js/zchat.min.js`（前端主逻辑，约 283 KB）
   - `https://zchat.appdoge.cn/assets/manifest.json`（PWA manifest，内含官方图标 `/icon.php/192`、`/icon.php/512`）
   - `https://zchat.appdoge.cn/assets/css/zchat.css`
4. 用正则/文本检索提取所有 `ajaxPost("action", ...)`、WebSocket `send()`、`uploadAvatarXhr`、`sendImage`、`global_search`、`get_notifications` 等逻辑。
5. 实际协议联调（登录、拉消息、WebSocket 收发、图片/头像上传、好友/群接口）验证字段与行为。

原始脚本和提取片段见 `reference/`。

## 2. 关键发现

### 2.1 接口形态
- 不是 REST，而是所有 HTTP API 走 `POST /` + `action=` 分发。
- 认证依赖 ZeroID 的 Cookie（`PHPSESSID` 等）以及登录后 HTML 中的 `CSRF_TOKEN`。
- 响应统一 `{success, msg, data}`，success 可能是 bool 或 字符串 `"true"`/`"false"`。

### 2.2 消息主通道是 WebSocket
- 拉历史走 `get_private_msgs` / `get_group_msgs`，发送文本和图片消息走 WebSocket `send_private` / `send_group`。
- 网页端每 20 秒 `ping`，连接后 `sync` 带最后消息 ID。
- `ack` 带 `client_seq` 和 `msg_id`；断线时网页端有最多 200 条的待发队列。

### 2.3 头像与图片
- 头像上传是 multipart `FormData`，文件字段固定为 `avatar`，action 为 `upload_avatar` / `upload_group_avatar`，返回 `data.avatar_url`。
- 图片消息上传走 urlencoded：`action=upload_private_image|upload_group_image`，`image_data=data:image/jpeg;base64,...`，返回 `data.url`；随后 WebSocket 发 `msg_type=image, content=<url>`。
- 图片缩略图约定：聊天图片可用 `<name>_thumb.<ext>`；头像不能用 `_thumb`（会糊）。
- 头像 URL 只接受相对 `storage/...` 路径（前端 `avUrl()` 会拒绝 `http://`、`https://`、`//`、`..`），客户端统一拼 `https://zchat.appdoge.cn/`。

### 2.4 好友/群管理接口
- 全部确认存在且命名直观：`global_search`、`add_friend`、`delete_friend`、`set_friend_remark`、`get_notifications`、`accept_friend`/`reject_friend`、`accept_join`/`reject_join`、`get_group_members`、`request_create_group`、`join_group`、`get_discover_groups`、`rename_group`、`set_announcement`、`remove_member`、`set_admin`、`leave_group`、`disband_group`。
- 没有单独“拉好友进群”的 action；官方网页通过发送特殊消息卡片 `__zchat_group_invite` 实现邀请。
- 建群/改名/改用户名/隐身等可能消耗 Z 积分；失败响应含 `data.need_points`。

### 2.5 官方账号与反馈账号
- 初始数据提供 `officialUid` / `officialName` / `officialAvatar`（官方前端缺省 officialUid=2，本项目用作「巨信ZChat」反馈入口）。
- 反馈账号 `zzz` 不是协议内置的固定账号，而是客户端通过 `global_search` 或现有好友列表解析；已是好友则进聊天，否则进入用户信息页可添加好友。

### 2.6 图标来源
- 官方图标不在 `assets/img/` 下，而在 `https://zchat.appdoge.cn/icon.php/192` 和 `/icon.php/512`（由 manifest.json 暴露）。
- 客户端使用 `/icon.php/512` 生成各尺寸 App 图标、启动图和登录页/关于页图标；底部 TabBar 图标为客户端自行绘制的灰色线性图标（避免跨 iOS 版本着色不一致）。

### 2.7 官方网页还存在的功能（未移植）
- 巨博：`jubo_list` / `jubo_post` / `jubo_delete`
- 小程序：`miniapps_list` / `miniapp_detail` / `miniapp_touch` / `miniapp_delete` / `miniapp_report`
- 网页 Push API 订阅：`push_config` / `push_subscribe` / `push_unsubscribe` / `push_set_mute`（与 iOS APNs 无关）
- 设备管理、签到、积分商城、兑换码、特别关心、发现站点、群推荐、语言切换（英文）等

## 3. iOS 5 兼容踩坑记录

### 3.1 构建与运行时

| 问题 | 原因 | 处理 |
|---|---|---|
| 登录后闪退且不保存会话 | `SecTrustSetPolicies` 是 iOS 6+ 才有的 Security 符号；iOS 5 上调用时 lazy bind 失败崩溃，发生在保存会话之前 | 移除该调用；NSURLConnection/CFStream 传入的 trust 本身已有 SSL policy，fallback trust 通过 `SecTrustCreateWithCertificates` + `SecPolicyCreateSSL` 设置策略 |
| 联系人/聊天页闪退 | `UITableView registerClass:forCellReuseIdentifier:` 与 `dequeueReusableCellWithIdentifier:forIndexPath:` 是 iOS 6 API | 改为旧式 `dequeueReusableCellWithIdentifier:` + 手动创建 |
| 字典/数组下标崩溃 | iOS 5 的 `NSDictionary`/`NSArray` 没有 `objectForKeyedSubscript:` / `objectAtIndexedSubscript:` 等 | 新增 `ZCLegacyCompat.m` 用 category 补齐（含 NSMutable 版本） |
| GCD 队列属性编译错误 | iOS 5 部署目标下 `dispatch_queue_t` 不是 ObjC 对象（`OS_OBJECT_USE_OBJC=0`），不能 `strong` 属性 | 去掉 `dispatch_queue_t` 属性，改用 `dispatch_get_global_queue` |
| `UITableView` 空白细分组头/尾 | 各页面自定义 section 高度返回 0/nil 时旧系统可能绘制默认细条；footer 8pt 也会出现异常空白 | 空 header 返回透明零高度 UIView、移除 8pt footer、footer 返回透明零高度 view，并设置 `tableFooterView` 为空的 UIView |
| 导航栏/TabBar 深色模式不变色 | 旧系统 `UITabBar` 没有 `barTintColor`，`UINavigationBar` 动态 tint 需要强制刷新；新版 TabBar 用了 `unselectedItemTintColor`（iOS 8+）导致编译报错 | 旧系统 TabBar 使用 `backgroundImage` + `selectedImageTintColor`；导航栏切换时重设 tintColor 并 `setNeedsLayout/Display`；移除不存在的 `unselectedItemTintColor` |

### 3.2 iOS 5 可用性核对技巧
- 用 `-Wunguarded-availability` 编译可找出高于部署目标的 API（如本次发现 `NSTextAlignment`、`NSLineBreakBy*`、`setEdgesForExtendedLayout`、下标语法等）。
- 枚举常量（`NSTextAlignment` / `NSLineBreak*`）虽然标记 iOS 6 引入，但数值与旧 `UITextAlignment` / `UILineBreakMode` 一致，运行期传整数不受影响。
- 检查 Mach-O 未定义符号（`llvm-nm -u`）可发现硬链接到不存在符号的问题（`SecTrustSetPolicies` 就是典型）。
- `UITabBar.backgroundImage` / `selectedImageTintColor`、`UIAlertViewStylePlainTextInput`、`textFieldAtIndex:`、`UINavigationBar barStyle/tintColor` 等都在 iOS 5 可用。
- `NSForegroundColorAttributeName` 是 iOS 6+，早期实现若在旧系统引用可能有非懒绑定风险，已改用系统 `barStyle = UIBarStyleBlack` 提供白色标题/按钮。

### 3.3 旧 iOS 设备限制（iPod touch 4 / iPhone 4S 等，256MB RAM）
- ImageIO 解码缩略图；`NSCache` 限制 countLimit=60、totalCostLimit=12MB。
- 收到 `applicationDidReceiveMemoryWarning:` 时清理图片内存缓存。
- 大图上传限制最大像素 512 / JPEG 0.82，图片消息压缩到 1280 / 0.78。
- 避免整段大图 base64 长期驻留；消息只存图片 URL/本地路径。
- 流、定时器、网络回调注意生命周期，防止释放后使用；WebSocket 回调中保留 `keepAlive` 强引用。

## 4. 偶发闪退排查笔记

已发现的确定性闪退：
1. iOS 5 登录时 `SecTrustSetPolicies` 缺失（v1.0 前修复）。
2. 下标语法/UITableView 新 API（兼容层/旧 API 修复）。
3. 早期 WebSocket 回调中释放 socket 导致 use-after-free（已在 `ZCWebSocket`/`ZCRemoteService` 修复）。

已做的通用加固（v261220-7）：
- 内存警告清图片缓存 + 缓存上限
- 渐变绘制对 `CGGradientCreateWithColors` 判空
- 空分组视图返回非 nil 透明视图
- 新页面数组下标和字典取值均有数量/类型判断
- 异步图片回调使用 weak self + 当前 path/content 比较，防止 cell 复用错图

仍可能闪退时需要收集：
- `Documents/zchat_boot.log`：客户端自己记录的未捕获异常（含 `NSException.callStackSymbols`）和 SIGABRT/SIGSEGV/SIGBUS/SIGILL/SIGTRAP
- 系统日志：`/var/mobile/Library/Logs/CrashReporter/` 或 `/var/logs/CrashReporter/` 中的 `ZChat` 日志

## 5. 客户端架构与协议映射

| 协议能力 | 客户端文件/方法 |
|---|---|
| ZeroID 登录/CSRF/Cookie | `ZCRemoteService loginWithUsername:password:remember:completion:`、`ZCSession`、`ZCSecurity` |
| action POST/响应处理 | `ZCRemoteService postAction:params:completion:` |
| multipart 上传 | `ZCHTTPClient POSTMultipart:...`、`ZCRemoteService uploadAvatarAction:...` |
| 初始数据解析 | `ZCRemoteService applyInitialData:` |
| 文本/图片发送 | `ZCRemoteService sendText:toPeer:completion:`、`sendImageData:localPath:toPeer:completion:` |
| WebSocket | `ZCWebSocket`、`ZCRemoteService webSocket:didReceiveText:`、`handleAck:`、`handleRecall:` |
| 头像/用户名 | `uploadAvatarData:`、`uploadGroupAvatarData:groupID:localPath:completion:`、`updateUsername:completion:` |
| 好友/群管理 | `searchWithKeyword:`、`addFriendWithID:`、`deleteFriendWithID:`、`setRemark:`、`fetchRequestsWithCompletion:`、`fetchGroupMembersWithGroupID:`、`createGroupWithName:`、`joinGroupWithID:`、`renameGroupWithID:`、`setGroupAnnouncement:`、`removeGroupMember:`、`setGroupAdmin:`、`leaveGroupWithID:`、`disbandGroupWithID:`、`fetchDiscoverGroupsWithCompletion:` |
| 离线演示 | `ZCMockService`（同名协议实现，本地模拟联系人与操作） |

## 6. 界面与主题笔记

- 底部四栏：消息 / 联系人 / 发现 / 我，使用 `UITabBarController` + 4 个 `UINavigationController`。
- 二级页面（聊天、搜索、新的朋友、好友/群信息、关于、发现群聊）设置 `self.hidesBottomBarWhenPushed = YES`。
- 主题统一在 `ZCUI.m`：
  - `ZCIsFlatStyle()`：系统版本 >= 7.0 为扁平
  - `ZCIsDarkModeEnabled()` / `ZCSetDarkModeEnabled()`：`NSUserDefaults` key `zchat.settings.darkMode`
  - `ZCThemeDidChangeNotification` 通知所有页面刷新
- 拟物风（iOS 5/6）：细竖纹背景、蓝色渐变导航栏、渐变气泡、白色描边卡片、系统拟物 TabBar 背景图
- 扁平风（iOS 7+）：纯色背景、`barTintColor` 导航栏、无描边卡片
- 深色模式：背景/卡片/文字/气泡/输入栏/提示条/TabBar 全部有对应深色调色板
- 版本号在 `Info.plist`：
  - pre-release：`vYYMMDD-N`（例如 `v261220-7`）
  - 正式版：`vYYMMDD`

## 7. 安装与测试提示

- 未签名 IPA 需要越狱设备 + AppSync Unified，或 Filza / 自签工具安装。
- 在线登录需要设备能访问 `zeroid.appdoge.cn`、`zchat.appdoge.cn:443`、`zchat.appdoge.cn:9060`；iOS 5 Safari 可正常打开登录页，但不同端口/子域名的 TLS 配置需以真机测试为准。
- 离线模式用于验证本地 UI、联系人、群聊、头像、深色模式、反馈导航等，不依赖网络。
- 如果在线登录失败：先查看 `Documents/zchat_boot.log` 是否出现 `remote_login_*` / `ws_trust_*` 等阶段标记。
