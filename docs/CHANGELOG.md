# 版本记录 / Changelog

版本号规范：
- Pre-release：`vYYMMDD-N`
- 正式版：`vYYMMDD`

## v261229-2（Pre-release）
- 新增「设置 → 通用 → 网络设置」SSL 传输方式选择：
  - 使用系统原生
  - 使用 MbedTLS
  - 自动（iOS 7 以下优先 MbedTLS，iOS 7+ 原生异常时回落）
  - 仅大文件/图片上传使用 MbedTLS（默认）
- 大文件/图片上传模式下，以下请求默认走 MbedTLS，其余普通请求走系统原生（SSL 异常仍可回落）：
  - 图片消息上传（`upload_private_image` / `upload_group_image`）
  - 发巨博（`jubo_post` / `jubo_upload_image`）
  - 打开小程序（`miniapp.php` 页面由客户端拉取后注入 iframe）及小程序编辑（`miniapp_detail` / `miniapp_publish` / `miniapp_update` / `miniapp_logo`）
  - 所有 multipart 上传及请求体 ≥ 32KB 的其他大请求
- 网络相关加固：
  - 系统原生通道大请求超时由 45 秒放宽到 180 秒，避免旧设备/弱网大文件上传被总超时掐断
  - MbedTLS 仅用于 HTTPS；非 HTTPS 或 MbedTLS 不可用时自动回退系统原生
  - 「使用系统原生」模式不再静默回落 MbedTLS；「使用 MbedTLS」模式强制走 MbedTLS
  - 小程序编辑页多文件提示移除过时的「原生 TLS 问题」说明
- 版本号更新为 `v261229-2`

## v261229-1（Pre-release）
- 修复后台挂起约 10 分钟后返回出现「安全校验失败，请刷新页面重试」并刷新/进群聊闪退的问题：
  - 识别 CSRF 失效提示，静默重新拉取站点页面 CSRF token 并自动重试原请求一次；仅重试仍失败时才进入会话恢复
  - 回到前台且 CSRF 超过 60 秒未更新时先静默刷新 token，再刷新在线状态与重连 WebSocket
  - 恢复登录时检测 `GET /` 是否被 302 到 ZeroID 登录页，避免误把登录页 CSRF 当站点 token 导致无限重试；确认 Cookie 失效后直接清理会话回登录页
  - 小程序提交/头像上传等路径同样识别 CSRF 失效并触发会话恢复
- 稳定性加固：
  - `ZCShowAlert` 改为队列串行展示，避免老系统在弹窗收起动画期间立刻 show 新弹窗导致 UIKit 闪退
  - 根控制器切换改为直接替换，避免旧系统 window 转场动画中卸载 TabBar/导航栈闪退
  - 设置页缓存大小回调改为整表 `reloadData`，避免后台返回/转场期间 `reloadRowsAtIndexPaths` 异常
- 版本号更新为 `v261229-1`

## v261228-1（Pre-release）
- 修复 iOS 4/5 随机闪退（无卡死）：为所有 GCD 后台队列与 NSOperationQueue 任务补齐 `@autoreleasepool`（历史库加载/JSON 落盘、离线快照读写、mbedTLS 网络解析、图片解码与压缩、缓存统计、录音/图片发送后台处理等），避免旧系统后台线程无自动释放池导致内存持续增长直至被系统终止
- 全局忽略 `SIGPIPE`，避免老系统下 CFStream/socket 写入已关闭连接时被信号直接终止进程；保活回调统一切回主线程执行
- 稳定性加固：巨博/小程序/评论/AppDoge 列表补齐数据源越界与类型保护；网页浏览与小程序页释放时停止加载并清空 `UIWebView.delegate`；保存图片到相册改为持有回调对象直至系统完成，避免页面提前释放造成悬空 delegate 闪退；巨博详情键盘通知改用安全 `getValue:` 读取矩形
- 版本号更新为 `v261228-1`

## v261227-1（Pre-release）
- 冷启动与离线缓存：有已保存在线 Cookie 时先加载本地身份、离线初始数据快照（不含 wsToken 等临时令牌）与本地历史并直接无动画进入主界面，不显示「正在恢复登录…」阻塞 HUD；离线可浏览缓存会话与历史、编辑保留草稿，联网并恢复会话后自动同步
- 掉登录修复：把 iOS 7 以下主用的 mbedTLS 错误统一映射到网络／证书／协议分类，修复超时、连接失败、握手中断不被识别为临时网络错误的问题；普通接口单次「未登录」文案与上传/在线状态探测的偶发 Auth 不再直接清空会话，而是自动触发单 flight 后台恢复（先缓存 CSRF 快速 `get_initial_data`，失败回退全新 HTML CSRF，网络异常按 1~20s 退避持续重试，回前台立即重试）；只有连续两次全新 CSRF 验证均被服务端判定未登录，或收到 WS `session_kicked`/`banned`、主动下线当前设备时才退出登录；手动登录/退出取消旧恢复代际防止互踩
- 流畅度与稳定性：历史库改后台读取解析并合并回主线程（避免覆盖加载期间新消息），未完成合并前禁止写回；主线程全量快照按 1 秒节流合并、JSON 序列化与原子写盘放串行后台队列；去掉消息头像/图片淡入和追加消息行淡入动画；历史损坏元素过滤防止未捕获异常
- 小程序修复：`zchatbridge://` 导航立即返回取消并改到下一主循环异步取消息，避免在 `shouldStartLoad` 内同步重入 JS；共享存储队列增加 20 秒看门狗与迟到响应忽略，单个挂起请求不再永久卡死后续读写；`miniapp_shared_get` / `miniapp_shared` 兼容 `response.data.data` 与 `response.data` 直返键值表两种结构并检查内层失败标记，解决「新FlppyBrid」等小程序授权后一直加载／同步不上的问题
- 其他：Cookie 恢复还原 `NSHTTPCookieOriginURL` 的 NSURL 类型；在线 Cookie 按 45s 节流随成功请求增量落盘并保存最新 CSRF 缓存
- 版本号更新为 `v261227-1`

## v261224-2（Pre-release）
- 复核 iPad / iOS 8~10 适配（对应反馈 uid `<tencent_CBA7AD5C7E484C61B98308FBDDD550559907@qq.com>`）：
  - 新增统一的键盘形态变化通知名 `ZCKeyboardWillChangeFrameNotificationName`（字符串字面量，避免在 iOS 4 上硬链接 iOS 5+ 符号）；聊天页、登录页、巨博详情/发布、AppDoge 选择页与文本输入弹窗在原有显示/隐藏监听之外补监听该通知。iPad 旋转、拆分/浮动键盘时系统只发该通知，修复输入栏停留在旧键盘高度、内容被键盘遮挡的问题
  - 「发现站点」页空状态标签补齐 `autoresizingMask`，修复 iPad 横竖屏切换后标签尺寸不跟随、提示文字偏向一侧
  - 网页浏览页无效地址提示改到 `viewDidAppear` 再弹出，避免 iOS 8~10 在 push 转场中弹窗被系统丢弃、用户看不到提示
- 版本号更新为 v261224-2

## v261224-1（Pre-release）
- 同步最新官方网页端（APP_VERSION 2.3.0）能力与接口：
  - 新增「双方确认删除聊天记录」全流程：`chat_delete_request` / `chat_delete_confirm`、聊天页更多菜单发起删除请求、`__zchat_del_chat_card` 卡片气泡展示与点击处理、WS `chat_delete_state` 实时同步状态并在对方同意后按卡片 ID 裁剪本地历史、会话列表摘要同步；本地历史批量裁剪一次异步落盘
  - 群管理新增「可被搜索」开关（`set_group_searchable`）与「群推荐 / 延长推荐 / 关闭推荐」（`set_group_recommend` / `cancel_group_recommend`），推荐后同步 Z 积分余额
  - Z 积分页新增「新人礼包」领取与「忽略后不再弹出」（`claim_newbie_gift` / `dismiss_newbie_gift`）；初始数据解析礼包字段与 `groupSearchable` / `groupRec` 映射
  - 发现页新增「发现站点」入口与站点列表（解析 `get_initial_data` 的 `discoverSites`），内置基于 `UIWebView` 的网页浏览页，支持跳转 Safari 打开
- 修复接口参数与官方不一致导致设置失效：官方 `set_invisible`、`set_searchable` 读取 `enabled` 参数，客户端原先传 `invisible` / `searchable` 导致隐身与账号可被搜索开关在服务端不生效，现已补传 `enabled`
- 与官方网页端同步违禁词本地预检（`chat.xhmc.ink` / `xhmc` / 星辉 等，不区分大小写）：发送文字表情、改用户名、发布/评论巨博、小程序名称与简介在提交前拦截并给出明确提示，发送前拦截不清空已输入文字
- 体验优化：聊天输入草稿按账号+会话自动保存，离开聊天页或切后台不丢草稿，下次进入自动恢复，发送成功后自动清除；服务端下发的会话 JSON 卡片摘要本地清洗为可读预览
- 兼容与闪退加固：移除 `NSURLConnectionDataDelegate`（iOS 5 起声明）协议硬引用以消除 iOS 4 dyld 缺协议符号风险；为聊天、通讯录、设备、积分、设置、发现群聊等列表补充 `indexPath.row` 越界保护；ActionSheet 回调统一校验按钮下标
- 版本号更新为 v261224-1
## v261223-10（Pre-release）
- 继续复核加固 iPad 4（iOS 8.4.1）启动闪退与 iOS 8~10 / iPad 适配：主界面 root 切换统一切回主线程，安装或卸载含 `UISplitViewController` 的 TabBar 时跳过 window 交叉淡入转场，避免分栏首次布局/释放冲突
- iPad 弹窗锚点加固：`ZCPresentModalController` 在 popover 锚点写入失败、父视图未挂载窗口或父控制器已在呈现其它控制器时安全放弃，避免 iOS 8~10 上 `NSInvalidArgumentException` 闪退
- `ZCShowActionSheet` 增加重复呈现与零尺寸锚点保护，防止 iPad `showFromRect` 异常
- 修复 iPad 竖屏折叠状态下点击会话可能重建双栏导致的布局异常：检测到分栏 `isCollapsed` 时直接在主导航栈 push 聊天页，并补齐分区越界与导航控制器空值校验
- 版本号更新为 v261223-10

## v261223-9（Pre-release）
- 全面加固 iPad 4（iOS 8.4.1）启动闪退与 iOS 8~10 / iPad 适配：仅 iOS 8+ 允许将 `UISplitViewController` 嵌入 `UITabBarController`（iOS 8 之前会直接抛异常导致启动闪退），iOS 4~7 iPad 自动使用单栏导航
- 含 iPad 双栏的主界面切换跳过 window 交叉淡入转场，避免 iOS 8~10 上转场与分栏首次布局冲突引发「看见启动图后闪退」
- iPad 双栏自愈标记延后至主界面稳定显示 2 秒后清除，覆盖首屏布局/加载阶段的闪退，确保下次冷启动自动降级单栏
- iPad 相册/头像选择与 `UIActionSheet` 增加窗口锚点校验，popover 锚点视图未挂载到窗口时安全降级/放弃，避免空锚点抛 `NSInvalidArgumentException`
- 会话列表点击会话替换分栏详情时校验 master 为 `UINavigationController`，避免异常构造 `viewControllers` 数组
- 版本号更新为 v261223-9

## v261223-8（Pre-release）
- 修复 iOS 4 dyld 启动即失败：在 `ZCARCCompat.c` 补齐 ARC 运行时缺失的 `objc_retainBlock` 符号；移除两个搜索页面对 `UISearchBarDelegate` 协议的硬引用（iOS 5 起其父协议 `UIBarPositioningDelegate` 在 iOS 4 UIKit 中不存在，会导致协议元数据引用缺失符号）
- 修复 iOS 4 进入主界面导航栏设置闪退：`UINavigationBar.tintColor`（iOS 5 新增属性）统一加 `respondsToSelector:` 保护
- 加固网络与解析稳定性：HTTP 请求头跳过非字符串/nil 值避免 `setValue:forHTTPHeaderField:` 抛异常；AppDoge 图标 HTML 非 UTF-8 解码失败时跳过正则匹配并校验匹配区间
- 修复多处列表与回调越界闪退隐患：通讯录、联系人搜索、好友/入群申请、好友资料、群资料等页面的 `cellForRow` / `didSelectRow` 补齐行号与分区边界检查；聚博帖子更新回调改用 `reloadData` 避免单行刷新不一致异常；设置页 ActionSheet 回调校验按钮下标
- 版本号更新为 v261223-8

## v261223-7（Pre-release）
- 重制发送 AppDoge 软件卡片页：拟物（iOS 4–6 金属底栏/渐变立体按钮/卡片投影）与扁平（iOS 7+ 简洁描边卡片）双皮肤；独立卡片 cell 展示圆角图标、名称、置顶徽标、`iOS5` 等兼容标签、版本与大小、更新日期与格式化下载量；选中态改为蓝色描边高亮 + 圆形勾选徽章，底部新增固定发送预览栏（实时显示将发出的软件卡片样式与发送大按钮，随键盘抬升）；补充数量统计、刷新按钮、加载指示、错误重试按钮、搜索代际去重与 cell 复用图标竞态保护
- 修复 iOS 4 布局与打开会话闪退隐患：iOS 4 无 `viewDidLayoutSubviews`，原仅在 `viewDidAppear` 回调一次导致 `tableView` 在首次 `reloadData`/`scrollToRowAtIndexPath` 时仍是 0×0；现补齐 `viewWillAppear` 与旋转结束后的布局回调，并在会话页 `viewDidLoad`/`viewWillAppear` 主动排版，滚动到底与键盘滚动前校验 tableView 尺寸及行数一致
- 兼容与线程安全加固：会话历史拉取回调、发送卡片回调、`ZCShowAlert` 统一切回主线程更新 UI；`ZCStore` 落盘在 `writeToFile:options:error:` 不可用时回退原子写入并净化账号目录名；会话打开关键节点写入 `zchat_boot.log` 事件追踪便于真机回溯
- 版本号更新为 v261223-7

## v261222-8（Pre-release）
- 修复 iPad 4（iOS 8.4.1）看见启动图后即闪退：iPad 双栏初始化加入「待完成标记 + 自愈降级」机制——若双栏构建/显示阶段在 iOS 8~10 崩溃，下次冷启动自动回退单栏导航保证可进入；`UISplitViewController` 改用独立 `UITabBarItem`（不再与会话列表共享同一实例）、设置 delegate 实现竖屏 collapse 返回 YES，并通过 `objc_msgSend` 运行时适配 iOS 8+ `preferredDisplayMode`
- iPad 详情栏占位提示改为随分栏宽度/横竖屏实时居中，不再硬编码 320×240 坐标
- 修复 iPad 上相册/头像选择直接全屏模态在 iOS 8~10 抛 `NSInvalidArgumentException` 的问题：`ZCPresentModalController` 统一按 iOS 8+ `popoverPresentationController`（KVC 动态设置锚点，避免 iOS 7 SDK 硬链接新类）与 iOS 4~7 `UIPopoverController` 以 popover 呈现，相机在 iOS 8+ 仍可全屏
- 修复 iPad 上 `UIActionSheet` 使用 `showInView:` 导致 popover 锚点缺失/错位：统一改为 `ZCShowActionSheet`，iPad 以 `showFromRect:inView:animated:` 呈现，iPhone 行为不变
- 补齐 iPad 竖屏/横屏 1x/2x 启动图（`Default-Portrait~ipad` / `Default-Landscape~ipad`），消除 iPhone 启动图在 iPad 上被拉伸的体验问题
- 版本号更新为 v261222-8

## v261222-7（Pre-release）
- 修复登录失败误判为成功：ZeroID 登录失败页会 302 回登录页并在 `window.ZC_FLASH_ERR` 给出「账号或密码不正确」等明确原因，且同样包含登录表单 `<input name="csrf">`；现在先判断 `ZC_FLASH_ERR`，并区分站点 CSRF 与登录表单 CSRF，避免密码错误被当成登录成功
- 登录失败弹窗明确说明原因：新增统一错误说明 `ZCLoginErrorMessageForError`，手动登录与冷启动自动登录失败分别提示「账号或密码不正确」「网络不佳/无法连接服务器」「连接超时」「服务器安全证书校验失败」「服务器暂时不可用」等具体原因，不再只显示笼统英文/系统文案
- 深度修复「总是掉登录」：区分认证失效与瞬时网络抖动，token 刷新、在线状态轮询等探测请求单次认证提示不直接踢下线，改为二次确认 `get_initial_data` 后才判定会话过期；收窄 `session` 关键字匹配，避免无关会话消息误触发过期
- 深度修复「重连连不上 / 需重启 App」：为 `refresh_ws_token` 增加 16 秒看门狗与代际校验，防止 `refreshingToken` 卡死导致永不刷新 WS token；回到前台立即重连并重置退避间隔；断开时摘除 socket delegate 防止迟到回调重复触发；socket 未连接且无重连定时器时补调度
- 弱网重试加固：登录页/主站 HTML GET、ZeroID 登录表单 POST 与幂等的 `get_initial_data` 对瞬时网络/服务器错误按 1s/2s/4s 退避重试，减少一次抖动就登录失败或掉线
- Cookie / mbedTLS 传输加固：过滤过期 Cookie 并同步 `NSHTTPCookieStorage` 访问；mbedTLS 建 Cookie 仅用 Domain + Path 并去掉 Domain 前导点，避免老系统 Cookie 创建失败导致登录态丢失；保留请求原有 `Accept` 头而非强制 `*/*`；仅在「记住登录」时恢复持久化 Cookie
- 版本号更新为 v261222-7

## v261222-6（Pre-release）
- 网络提速与并发优化：mbedTLS HTTP 通道拆分为「API 队列（4 并发）」与「图片/语音下载队列（老系统 2 并发）」，图片/语音下载慢不再占满槽位卡死拉消息、在线状态与操作接口
- 列表流畅度：每 60 秒在线状态轮询仅在好友上下线状态真正变化时才广播刷新联系人/会话表，减少无意义 `reloadData` 抖动
- 语音体验：新增本地语音磁盘缓存——播放过的语音二次点击秒播、不重复耗流量、断网可重听；自己刚发出的语音上传成功后自动缓存本地录音，回听不必再联网下载；中途切走取消播放时已下载的语音也会落缓存
- 音频会话修复：手动停止语音播放（未播完自然结束）时同步释放 `AVAudioSession`，避免持续占用播放会话影响后续录音/播放切换
- 内存安全加固：`NSURLConnection` 通道增加 32MB 响应缓冲上限（`Content-Length` 预判 + 流式接收双重判断），防止异常超大响应在 256MB 内存老设备上撑爆内存闪退
- 缓存清理优化：「清空图片缓存」的文件删除移到解码串行队列执行，消除主线程批量删文件卡顿，并与缓存写入串行化避免边删边写竞争
- 公告弹窗体验：站点公告改为等待主 Tab 界面稳定显示后再弹出（转场/splash 阶段延迟重试），避免登录转场期间弹窗被吞或层级错乱
- 版本号更新为 v261222-6

## v261222-5（Pre-release）
- 输入区功能区 AppDoge 按钮图标改为大写「A」（重绘 `chat_appdoge.png` / `chat_appdoge@2x.png` 透明底图标，沿用统一染色与点击逻辑）
- 修复 iOS 7+ 顶栏标题颜色 attribute key 误写为变量名导致未生效（真实值为 `NSColor`）
- 优化功能区收起动画：面板先随输入栏高度收缩，动画结束后再隐藏，不再瞬间消失
- 断线重连横幅淡入补充 `BeginFromCurrentState`，快速切换状态时不抢动画
- 版本号更新为 `v261222-5`

## v261220-39（Pre-release）
- 修复：iOS 5/4 启动即闪退风险——ZCUI 不再直接硬链接 iOS 6+ 才导出的 `NSForegroundColorAttributeName` 全局符号（改用等价字符串字面量）
- 修复：断线/弱网排队消息在 15 秒后被误判“发送失败”、随后重连又真实发出——ack 超时改为帧真正写入 WebSocket（立即发送或重连补发 flush）后才启动；本地待发队列超 200 条被丢弃时同步把对应消息标记失败
- 修复：乐观气泡（`local-<seq>`）在 ack 前若先收到历史拉取或自消息回显，会产生重复气泡并残留一条假失败——按内容/类型/发送者认领合并本地 pending 消息
- 修复：发送/加号/表情等按钮按下缩放 0.90 缩小触摸命中区导致边缘点击丢触——改为不改动命中框的透明度按压反馈
- 修复：聊天键盘动画未使用系统键盘曲线、键盘收完后列表才延迟滚动、收键盘不回正位置——曲线与键盘同步并在动画块内对齐底部
- 修复：iOS 7+ 登录页裸 `UINavigationBar` 位于 y=0 被状态栏压住上半部分——iOS 7+ 自动下移避开状态栏高度
- 新增：点击后台本地通知“查看”跳转到对应会话（支持冷启动自动登录完成后跳转）；登录后在 iOS 8+ 主动申请本地通知权限（NSClassFromString 动态调用，避免旧系统类符号硬链接）
- 加固：WebSocket 分片消息累计大小限制为 4MB，防止分片帧绕过单帧上限耗尽老设备内存
- 版本号更新为 v261220-39

## v261220-38（Pre-release）
- 浅色模式顶栏改黑：iOS 5/6 浅色、深色模式统一为黑色拟物玻璃渐变顶栏（白字、系统深色拟物按钮），更贴近早期 QQ 1.0 / 微信 2.5 的 iPhone 4S 观感
- iOS 7+ 扁平风格改为交还系统原生半透明顶栏与 TabBar（`translucent = YES`、不再铺不透明底色），保证系统自带的毛玻璃/亚克力效果可用；浅色深字、深色白字
- 状态栏随顶栏适配：iOS 5/6 白字（`UIStatusBarStyleBlackOpaque`）；iOS 7+ 浅色模式深色字、深色模式白字（`UIStatusBarStyleLightContent`）
- 登录页标题颜色改用统一顶栏标题配色（`ZCNavigationBarTitleColor`）
- 版本号更新为 `v261220-38`

## v261220-37（Pre-release）
- 浅色模式导航栏由高饱和蓝色改为近白浅灰（iOS 7+ 扁平 `#F7F7F7`；iOS 5/6 拟物浅灰玻璃渐变），标题改为深色文字、按钮保留蓝色；深色模式维持黑色顶栏
- 登录页顶栏与「关于」页图标改用官方无背景透明 `zchat_logo.png` / `zchat_logo@2x.png`（144×144 透明双气泡，1x 为 72×72），去掉原来的圆角遮罩与水彩底板；App 图标（Icon.png / Icon-180.png 等）保持不变
- 日志/关于页等导航栏共用同一配色，浅色模式下状态栏保持深色文字
- 版本号更新为 `v261220-37`

## v261220-36（Pre-release）
- 动画与流畅度优化：聊天新消息改为增量插入动画（insertRows），不再整表 reloadData 闪烁
- 下拉刷新箭头随下拉距离连续旋转，状态文字切换交叉淡入；结束时复位
- 图片气泡 / 头像加载完成淡入；语音播放时声波条做轻微呼吸动画
- 加号、功能按钮、发送、表情按钮增加按压缩放回弹反馈；发送按钮可用态 alpha 平滑过渡
- HUD / Toast 入场缩放淡入；深色模式切换、登录↔主界面切换改为交叉淡入转场
- 性能：联系人页 viewWillAppear 去掉重复整表刷新；主题切换回调在主线程同步生效
- 版本号更新为 `v261220-36`

## v261220-35（Pre-release）
- 新增语音消息接收：语音气泡（播放/停止符号 + 声波条 + 时长），点击气泡播放/停止，支持接收方语音消息与本地录音回放
- 修复发送语音「没有声音/无法播放」：录音结束后等 `audioRecorderDidFinishRecording:` 把 m4a 写完再读文件上传，避免半截文件；录音会话改用 PlayAndRecord（默认扬声器），录音参数改为 44.1kHz/AAC 64kbps/High
- 发送前用 AVAudioPlayer 校验录音文件可解析且时长正常，坏文件不再发出；播放/录音会话切换互不干扰
- 语音内容解析兼容 JSON（url/duration）与 `storage/voice/...` 路径，预览文本显示 `[语音]`
- 版本号更新为 `v261220-35`

## v261220-34（Pre-release）
- 新增「登录设备管理」：「我」页账号分组入口，参考官方网页端 list_devices / kick_device 实现设备列表与下线
- 设备列表展示设备名、IP、最近活跃时间并标注当前设备；下线其它设备需验证账号密码（兼容 iOS 4 密文输入）
- 下线当前设备时按本地会话过期流程静默返回登录页
- 修复：自动登录每次都提示「失败」——CSRF 提取兼容新版页面的 window.ZC_CSRF / name=csrf 格式，会话有效性改由 get_initial_data 判定
- 修复：登录过期时的自动登录失败不再弹出警告，改为静默回退登录页，仅在真实网络/服务器错误时提示
- 复核：输入区功能栏保持「只留图标、无文字」（无障碍标签保留）
- 版本号更新为 `v261220-34`

## v261220-33（Pre-release）
- 输入区功能面板拟物化（iOS 6 及以下）：金属渐变底图 + 立体圆角功能按钮，扁平系统保持简洁
- 功能按钮去掉文字只留图标（无障碍标签保留原名称），触控区 48pt 居中方形
- 修复：无网络时语音发送使「按住说话」按钮永久置灰
- 修复：下拉刷新与进行中的加载冲突时刷新头卡住不收起
- 性能：聊天单聊头像查找改为每轮缓存，避免逐个 cell 扫描全部联系人
- 性能：消息气泡布局按宽度缓存，减少重复文本测量；巨博列表增加行高缓存与日期格式化器复用
- 修复：联系人页「未登录」状态未重置文字颜色
- 版本号更新为 `v261220-33`

## v261220-8（Pre-release）
- 实现「巨博」功能：发现页入口开放，时间线展示动态（头像/昵称/文字/图片/时间）
- 巨博分页加载（`jubo_list` + `before_id`）、刷新、发布（`jubo_post`）、删除自己的动态（`jubo_delete`）
- 巨博图片点开全屏查看，复用现有图片缓存与主题
- 服务层新增巨博协议方法，在线/离线（演示）双模式均可用；离线模式提供本地模拟动态
- 新增 `ZCJuboPost` 模型与 `ZCJuboViewController` 页面
- 版本号更新为 `v261220-8`

## v261220-7（Pre-release）
- 底部导航栏添加图标（消息 / 联系人 / 发现 / 我）
- 修复深色模式下导航栏 / TabBar 颜色不随模式切换
- 隐藏列表页空白分组头 / 分组尾和多余分隔线
- 群成员超过 8 人默认折叠，可展开 / 收起
- 稳定性加固：内存警告清理图片缓存、限制缓存大小、渐变绘制判空
- 版本号更新为 `v261220-7`

## v1.0.0-pre1（Pre-release，首个公开测试版）
- 零号版本：ZeroID 在线登录、离线演示、单聊/群聊、图片消息、头像/群头像
- 登录页重做为经典 QQ/微信风格，支持直达 ZeroID 注册和忘记密码页
- 添加设置页：头像/用户名修改、深色模式、清空缓存、关于、退出登录
- 替换为 ZChat 官方图标
- iOS 5.0 兼容：去掉 iOS 6 API、补齐容器下标、移除 `SecTrustSetPolicies`
- 好友搜索/添加/删除/备注、新的朋友审批、群搜索/创建/发现/成员管理/群公告等
- 设置页反馈入口：邮箱、ZChat 账号 zzz、官方账号「巨信ZChat」
- 关于页加入 GitHub 仓库、客户端作者 qwq672、ZChat 作者 根浩君
- 底部四栏导航：消息 / 联系人 / 发现 / 我
