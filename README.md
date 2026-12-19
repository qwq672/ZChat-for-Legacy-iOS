# ZChat for Legacy iOS

一个面向旧版 iOS 设备的第三方 ZChat 客户端，使用 Objective-C + UIKit + Theos 编写，最低支持 **iOS 5.0**（armv7），同时兼容 iOS 6 / iOS 7+ 界面风格。

> 本项目是非官方客户端，与 ZChat / ZeroID / AppDoge 官方没有隶属关系。协议分析内容来自官方网页前端公开脚本，仅用于兼容与学习研究。

- 仓库：https://github.com/qwq672/ZChat-for-Legacy-iOS
- 当前版本：`v261220-8`（Pre-release）
- 发布页：https://github.com/qwq672/ZChat-for-Legacy-iOS/releases/tag/v261220-8
- 客户端作者：qwq672
- ZChat 作者：根浩君
- 许可证：MIT（见 `LICENSE`）

---

## 一、这个压缩包里有什么

```text
README.md                         本文件：项目说明 + 协议资料索引
LICENSE                           项目 MIT 许可证
docs/
  ZChat-Protocol.md               ZChat 协议总览（认证、初始数据、消息、头像、好友、群聊）
  API-Actions.md                  官方前端调用的全部 action 清单与用途说明
  Auth-and-ZeroID.md              ZeroID SSO 登录、Cookie、CSRF、注册/找回密码直达
  WebSocket.md                    WebSocket 连接、帧格式、消息类型、同步/重连
  Reverse-Engineering-Notes.md    逆向方法、iOS 5 兼容要点、已知限制与排查笔记
reference/
  zchat.min.js                    官方网页前端脚本快照（来源：https://zchat.appdoge.cn/assets/js/zchat.min.js）
  actions.json                    从官方脚本中提取的 action 调用片段（自动整理，便于检索）
  manifest.json                   官方 PWA manifest（包含官方图标地址 /icon.php/512）
implementation/
  ZChat/                          客户端完整 Objective-C 源码与资源
  scripts/build-ipa.sh            Theos 构建 + ldid 伪签名 + 打包 IPA 脚本
```

说明：
- `reference/zchat.min.js` 是 2026-12-20 从官方站点公开静态资源下载的快照，仅作协议对照参考。
- 官方前端脚本没有包含敏感密钥；文档中也没有保存任何账号密码或 Cookie。
- 客户端源码基线为提交 `fda02cb`（tag `v261220-7`），本次在其上新增巨博功能（`v261220-8`）。

---

## 二、客户端主要功能

### 账号
- ZeroID 在线登录，保留离线演示模式（本机模拟，便于无网络调试）
- 登录页一键打开 ZeroID 注册页、忘记密码页
- 自动保存登录状态（在线模式保存 Cookie；离线模式保存本地账号）

### 消息
- 单聊、群聊
- 文字消息、图片消息（选图/拍照、上传、缩略图、点击全屏查看）
- WebSocket 实时收消息，进入聊天页/回到前台自动拉取历史，不需要手动刷新
- 消息发送状态（发送中/发送失败）、失败提示、角标未读数

### 头像与个人资料
- 用户头像、群头像显示与上传
- 设置页修改自己的头像、用户名
- 好友备注名、群名称、群公告

### 好友与群聊管理
- 搜索用户 / 群聊（global_search）
- 添加好友、删除好友、修改备注名
- 新的朋友：好友请求、入群请求审批
- 群成员列表、按角色显示群主/管理员
- 建群、申请加群、发现群聊
- 更换群头像、改群名、改群公告、设/取消管理员、移除成员、退群、解散
- 群成员超过 8 人时默认折叠，可点击展开/收起

### 巨博（Jubo）
- 发现页「巨博」入口已开放，进入后以时间线展示动态（头像 / 昵称 / 文字 / 图片 / 时间）
- 分页加载（下拉到底部点「加载更多」，通过 `before_id` 拉取更早动态）与「刷新」
- 发布巨博：底部滑出输入框，调用 `jubo_post` 发布
- 删除自己的动态：仅本人动态显示「删除」，二次确认后调用 `jubo_delete`
- 点击动态内图片进入全屏查看，复用现有图片缓存/解码
- 在线模式对接官方 `jubo_list` / `jubo_post` / `jubo_delete`；离线演示模式提供本地模拟数据
- 适配 iOS 5 旧式 API 与深浅色主题

### 界面与设置
- 底部四栏导航：消息 / 联系人 / 发现 / 我
- iOS 5/6 拟物风格（细竖纹背景、渐变导航栏/气泡、系统拟物控件）；iOS 7+ 自动切换扁平风格
- 深色模式开关，登录页、列表、聊天、设置、TabBar 同步切换
- 清空图片缓存、关于页（GitHub 仓库、作者、官方网站、版本号）
- 反馈入口：邮箱、ZChat 账号 zzz、官方账号「巨信ZChat」
- 使用 ZChat 官方图标（`/icon.php/512`）

### 尚未实现 / 预留
- 发现页「小程序」入口仍显示“敬请期待”（巨博已实现，见上）
- 本地通知 / 后台推送通知尚未实现
- 语音消息尚未实现（官方前端存在语音上传逻辑）
- 巨博暂不支持图片/视频附件发布（官方 `jubo_post` 仅提交 `content` 文本），可展示服务端返回的图片
- 官方网页的签到、积分商城、设备管理、Z 积分记录、应用商店、发现站点、小程序完整功能等暂未移植

---

## 三、工程结构与构建

### 目录结构
```text
ZChat/
  Makefile
  Resources/             Info.plist、图标、启动图、ISRG Root X1 证书
  ZCAppDelegate.*        应用生命周期、根控制器切换（登录页 / 四栏 Tab）
  ZCChatClient.*         登录/恢复/退出的统一入口
  ZCChatService.h        业务服务协议
  ZCRemoteService.*      在线模式：ZeroID 登录、HTTP action、WebSocket、消息/好友/群
  ZCMockService.*        离线演示模式：本地联系人、消息、群与好友管理模拟
  ZCWebSocket.*          自实现 RFC6455 WebSocket（CFStream + 自定义 TLS 校验）
  ZCHTTPClient.*         NSURLConnection 封装（form/multipart/GET、自定义证书校验）
  ZCSecurity.*           服务器证书链校验（内置 ISRG Root X1 锚点）
  ZCSession.*            NSUserDefaults 会话/Cookie 持久化
  ZCStore.*              本地消息存储（按账号/会话）
  ZCLoginViewController.*    登录页
  ZCContactsViewController.* 消息列表（原会话列表）
  ZCAddressBookViewController.* 联系人（好友/群聊）
  ZCDiscoverViewController.*    发现 + 发现群聊 + 巨博入口
  ZCJuboPost.*                  巨博动态模型
  ZCJuboViewController.*        巨博：列表/分页/发布/删除/图片查看
  ZCSettingsViewController.*    我/设置 + 关于 + 反馈
  ZCContactSearchViewController.* 搜索用户/群聊 + 建群
  ZCNewFriendsViewController.*    好友/入群请求
  ZCFriendInfoViewController.*    用户信息 / 群成员信息
  ZCGroupInfoViewController.*     群信息与群管理
  ZCChatViewController.*          聊天页
  ZCMessageCell.*                 消息气泡/头像/图片
  ZCImageLoader.*                 图片下载、磁盘/内存缓存、缩略解码
  ZCListCell.*                    通用列表 Cell
  ZCLegacyCompat.m                iOS 5 容器下标语法兼容
  ZCUI.*                         颜色/主题/拟物与扁平/TabBar 样式/HUD
  ZCUtil.*                        Base64、SHA1、编码、时间、工具
  ZCBootTrace.*                   启动与异常/信号日志
```

### 本地构建（Linux + Theos + iOS 7.1 SDK）
依赖：
- Theos：https://github.com/theos/theos
- L1ghtmann/llvm-project 的 `iOSToolchain-x86_64.tar.xz`
- iPhoneOS 7.1 SDK（项目中 CI 使用 `guoch/iPhoneOS7.1.sdk`）

```bash
export THEOS=/opt/theos
./scripts/build-ipa.sh
# 输出：build/ZChat-1.0-unsigned.ipa
```

CI 配置见仓库 `.github/workflows/build-ipa.yml`，push main 后自动构建并上传 IPA artifact。

### 版本号规范
- Pre-release：`vYYMMDD-N`（如 `v261220-7`，yy/mm/dd 为日期，N 为当天第几次测试版本）
- 正式版：`vYYMMDD`（经过测试后再发布）
- 当前 `Info.plist`：`CFBundleShortVersionString = v261220-8`，`CFBundleVersion = 261220-8`

---

## 四、iOS 5 兼容要点（摘要）

详细记录见 `docs/Reverse-Engineering-Notes.md`，核心点：
- 部署目标 `TARGET := iphone:clang:7.1:5.0`，`ARCHS := armv7`，`Info.plist` `MinimumOSVersion = 5.0`
- 不使用 iOS 6+ 的 `UITableView registerClass:forCellReuseIdentifier:` / `dequeueReusableCellWithIdentifier:forIndexPath:`，统一旧式复用
- iOS 5 的 `NSDictionary` / `NSArray` 没有 `objectForKeyedSubscript:` / `objectAtIndexedSubscript:` 等下标方法，`ZCLegacyCompat.m` 补充兼容实现
- iOS 5 的 GCD 对象不是 Objective-C 对象，不能用 `strong` 属性保存 `dispatch_queue_t`，图片解码使用 `dispatch_get_global_queue`
- `SecTrustSetPolicies` 为 iOS 6+ 符号，iOS 5 上调用会因符号缺失崩溃，已移除
- `UITabBar` 旧系统没有 `barTintColor` / `unselectedItemTintColor`，使用 `backgroundImage` + `selectedImageTintColor` 适配深色
- 所有 iOS 7+ 属性和 API 均通过 `ZCIsFlatStyle()` / `respondsToSelector:` 分支保护

---

## 五、已知问题与限制

1. iOS 5 真机上仍偶发闪退；闪退后请保留 `Documents/zchat_boot.log` 以及系统 `/var/mobile/Library/Logs/CrashReporter/`（或 `/var/logs/CrashReporter/`）日志。
2. 官方接口没有直接“拉好友进群”的接口，群邀请在网页端是通过特殊卡片消息实现的。
3. 创建群聊、修改群名、修改用户名等操作可能消耗 Z 积分，客户端会把服务器的积分/权限错误原样提示。
4. 小程序、本地通知/推送、语音消息以及巨博图片发布等尚未实现（巨博浏览/发布/删除已支持）。
5. 未签名 IPA 需要越狱设备 + AppSync Unified，或 Filza / 自签工具安装。

---

## 六、反馈与联系

- 客户端作者：qwq672
- 项目仓库：https://github.com/qwq672/ZChat-for-Legacy-iOS
- 邮箱反馈：b167963232@163.com
- ZChat 反馈：账号 `zzz` 或官方账号「巨信ZChat」
- ZChat 作者：根浩君

---

## 七、协议文档快速索引

- 想了解登录/Cookie/CSRF：看 `docs/Auth-and-ZeroID.md`
- 想了解接口字段与 action：看 `docs/ZChat-Protocol.md` 和 `docs/API-Actions.md`
- 想了解 WebSocket 帧与消息类型：看 `docs/WebSocket.md`
- 想了解逆向方法、旧 iOS 坑点、客户端映射：看 `docs/Reverse-Engineering-Notes.md`
- 想直接查官方原始调用片段：看 `reference/actions.json` 和 `reference/zchat.min.js`
