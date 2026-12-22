# 网页多开 iOS 版 · 多站点独立环境启动器

基于 **iOS 17.0+** 原生 **Swift / SwiftUI + WKWebView** 开发的多账号/多站点隔离浏览器（原 Muse Launcher iOS 版，继承底层数据容器与代理能力，覆盖安装无损保留旧账号与登录态）。

## v1.3.3 新增特性

- **`github.com` 轻量高频汉化（参考 [`setube/github-chinese`](https://github.com/setube/github-chinese)）**：内置轻量中文词表（严格避开代码区、README 正文、用户名、仓库名、文件路径与分支/提交哈希），支持 `<relative-time>` 时间中文化、顶部地址栏一键「中 / EN」无损切换、全局设置开关及新建账号 **GitHub** 快捷预设。
- **`x.com` 屏幕中间右滑返回**：在 `x.com` 任意存在左上角返回键的子页面（帖子详情、个人主页、搜索结果等）支持屏幕中间从左往右划动返回，左侧弹出半透明返回箭头小胶囊；自动避开多指缩放、纵向滚动、横向滚动容器、图片轮播、输入框与文本选中。
- **左侧导航栏黄点呼吸通知提醒**：后台存活账号收到新回复或通知时（覆盖 **Muse 回复完成/需审批** 无需开启任务面板自动生效、网页 `Notification` API、标题未读数以及 X / GitHub / Antigravity 未读信号），左侧导航栏对应头像右下角绿点变为轻微呼吸的暖黄色圆点，切入该账号查看后自动恢复绿点。

## v1.3.2 新增特性

- **修复 `antigravity.google.com` 图标字体误译并补全反馈弹窗汉化**：运行时向汉化引擎注入图标字体守卫（识别 Material Symbols / Google Symbols / `getComputedStyle.fontFamily`），彻底解决顶部 `feedback` 变「反」、弹窗 `info` 变「说」的问题；同时补全网页版「发送反馈」弹窗中文词条。
- **全局禁止 WebRTC 防 IP 泄露（默认开启）**：在 `WKWebView` 主页面与隐藏 `iframe` 文档启动阶段屏蔽 `RTCPeerConnection` / `webkitRTCPeerConnection` 等 WebRTC 接口，防止绕过代理泄露真实本地与公网 IP；全局设置提供开关（保留麦克风语音能力）。
- **后台返回与网络切换自动激活代理**：新增 `127.0.0.1` 回环端口存活探测、退后台时长检测与 `NWPathMonitor` 网络切换监听，回前台自动热重启 `sing-box`（优先复用原端口不丢网页状态），同步恢复 `LocalLoopbackServer` 并在设置页提供「重新激活内置代理」按钮。

## v1.3.1 新增特性

- **顶部地址栏全局书签**：在「首页」按钮右侧新增书签按钮（当前页已收藏时亮起实心图标），弹出面板支持一键收藏当前网页、手动添加、编辑、拖动排序与删除，全 App 所有账号通用。
- **外部应用跳转拦截提示**：当 `x.com` 等网页尝试跳转到手机端 App（`twitter://`、`x://` 等非网页协议或 App Store 链接）时，弹出提示框供选择「允许跳转 / 拒绝 / 本次会话不再提示该应用」。
- **`antigravity.google.com` 顶部「发送反馈」纯图标保护**：保留 `Send Feedback` 不被翻译并隐藏顶部栏该按钮文字标签，仅保留图标显示，避免窄屏挤压。
- **应用密码锁（含提示词）**：全局设置新增应用密码功能，开启后冷启动与后台返回需输入密码解锁，支持填写与修改密码提示词；密码仅以加盐 `SHA-256` 哈希形式保存，不存明文。

## v1.3.0 新增特性

- **应用更名「网页多开」**：所有用户可见名称（桌面显示名、抽屉标题、权限说明、快捷方式引导）统一更新为「网页多开」。
- **自定义网址多开**：
  - 每个账号可独立绑定专属首页网址（默认 `https://muse.ai/`），新建卡片支持一键预设 **Muse / X (`x.com`) / Antigravity (`antigravity.google.com`)** 或输入任意自定义网址。
  - 左侧栏底部新增地址栏开关按钮，可按需展开/收起顶部极简控制条（后退 / 前进 / 刷新 / 回首页 / 输入网址跳转）。
  - Muse 专用脚本仅在 `muse.ai` 注入，避免影响其他站点；悬浮返回按钮与登录态检测自动按站点适配。
- **`antigravity.google.com` 网页自动汉化（参考 [`yuexps/Antigravity-Hans`](https://github.com/yuexps/Antigravity-Hans)）**：
  - 内置最新汉化引擎离线可用，严格隔离代码区与 AI 回复正文，自动隐藏桌面端注入按钮防止小屏遮挡。
  - 顶部地址栏提供一键「中 / EN」实时切换，全局设置支持总开关、「选项名保留英文」及从 GitHub **在线更新汉化词库**。
- **启动行为与空白待选界面**：
  - 支持三种启动模式：**记住上次打开的账号**、**指定默认账号**（抽屉账号菜单或账号配置页也可一键设为启动默认）、**启动空白界面（不自动加载网页）**。
  - 空白待选页零预加载，展示简洁的账号卡片列表与新建入口，点击后再按需加载网页。

## 功能特性

- **多账号完全隔离**：每个账号使用独立的持久化 `WKWebsiteDataStore(forIdentifier:)`，Cookie、localStorage 与登录态互不串用。
- **每账号独立代理**：
  - 原生支持 `http` / `https` / `socks5`（通过 iOS 17 `WKWebsiteDataStore.proxyConfigurations` 实现）。
  - **v1.1.0 起内置 `sing-box 1.12+` 核心（无需 VPN / NetworkExtension 权限）**：支持在账号配置页直接粘贴 `vless://`（含 Reality / Vision / WS / gRPC / uTLS）、`anytls://`、`trojan://`、`ss://`、`vmess://`、`hysteria2://`（`hy2://`）、`tuic://` 分享链接，或原生 `sing-box` outbound JSON（`{...}`）。
  - **v1.2.0 新增订阅池与格式兼容升级**：
    - 全面兼容 Shadowrocket Base64 编码 `vless://`、双重编码 `path`、Cloudflare Early Data（`ed=2048`）、以及 SIP003 `plugin=obfs-local;obfs=websocket;...` 格式的 `trojan://` 链接；
    - 支持持久化管理多个订阅链接（URL 加密存储于 Keychain），兼容 **Base64 / 明文多行 URI / Clash YAML / sing-box JSON** 全格式解析；
    - 支持关键词/协议过滤、**5 路并发内置 `sing-box` 真实测活**并按延迟自动排序、「仅看可用」与「仅看未分配」筛选、跨账号已占用节点提示；选中已测通节点填入账号配置页后可免二次测活直接保存。
  - **严格防 IP 泄漏（Fail-Closed）**：进程内本地回环代理按账号独立鉴权分流，无 `direct` 出站；节点异常或未就绪时严格阻断请求，绝不静默回落系统直连。
  - **安全与测活**：全部账密与节点配置加密存储于 iOS Keychain；导出备份默认自动脱敏；保存前自动执行 10 秒真实测活并显示协议、耗时与出口 IP / 国家；同时保留本机端口探测（`7890–7899`、`6152`、`6153`、`1082`、`8888`）。
- **高保真布局与 iPhone 适配**：保留左侧窄头像栏、侧滑抽屉、名称/标签实时搜索、拖动与菜单排序（上移 / 下移 / 置顶 / 置底）、全屏沉浸浏览、外部网页悬浮「返回 Muse」按钮、日夜主题与 `muse.ai` 实时联动、以及 `跟随系统 / 简体中文 / English` 双语切换。
- **媒体下载与语音权限**：支持 `blob:` / `data:` / `http(s):` 流式下载至相册或文件目录（支持自定义下载目录）、长按保存媒体、以及麦克风权限直通。
- **iOS 快捷启动**：支持 `muselauncher://open?account=<id>&token=<tok>&fullscreen=1` URL Scheme、Apple 快捷指令（`AppIntents`）以及 Safari 添加到主屏幕向导。
- **完整进阶模块移植**：
  - **4 档自动审批助手**（`L0–L3`，v2.5-launcher）
  - **跨账号主任务面板**（最多 50 条任务，支持 `/` → `/thread/...` 自动迁移）
  - **合并会话 / 联合工作组**（兼容 `merged_pools.json` v1，周额优先自动无感切号、余额模式二次确认、本地回环临时媒体流转与阅后即焚）
  - **跨账号共享空间**（兼容 `manifest.json` v1 与 `.musespace.zip` 归档，成员创建后锁定）
  - **确定性多账号工作流引擎**（兼容 `workflow.json` v1 有向无环图 DAG 调度）
  - **沙箱插件系统**（支持 `muse-launcher-plugins` 在线插件库与本地 `.zip` 导入、独立 `PluginStorage`、实时 Muse 燃料桥与 `AVSpeechSynthesizer` + `SFSpeechRecognizer` 语音桥）
- **后台策略**：默认采用标准 iOS 省电模式，同时在全局设置中提供可选的**后台持续保活**开关（默认关闭）。
- **应用内更新**：对接本仓库 GitHub Releases，支持查看更新日志、下载链接与 TrollStore 一键安装链接。

## 安装方法

前往 [**Releases**](../../releases) 页面下载最新未签名 `.ipa`（`MuseLauncher-v<版本>-unsigned.ipa`），使用 **TrollStore（巨魔商店）**、**SideStore**、**AltStore**、**Sideloadly** 或轻松签 / 全能签等工具安装至 iOS 17.0+ 的 iPhone。

### 可选：GitHub Actions 自动签名

如需在 CI 中同时产出已签名 `.ipa`，请在仓库 `Settings -> Secrets and variables -> Actions` 中配置以下 Secrets：

- `P12_BASE64`：Base64 编码的 `.p12` 证书
- `P12_PASSWORD`：`.p12` 证书密码
- `PROVISIONING_PROFILE_BASE64`：Base64 编码的 `.mobileprovision` 描述文件

## 本地构建

在装有 Xcode 16+ 与 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 的 macOS 上运行：

```bash
xcodegen generate
open MuseLauncher.xcodeproj
```

## 隐私与免责声明

- 无任何统计、追踪或第三方广告 SDK。
- 本项目为面向 `muse.ai` 网页版的非官方个人效率工具，与 Meta / `muse.ai` 官方无关，使用时请遵守目标服务条款与当地法律法规。

## 开源协议

[MIT](LICENSE)
