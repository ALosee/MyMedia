# MyMedia 个人媒体播放器 · 技术方案 v0.1

**日期**：2026-11-17  
**目标平台**：Android / Windows / Linux / macOS（预留 iOS、Android TV）  
**一句话**：Flutter 做四端 UI，libmpv 做播放内核，OpenList 做网盘聚合，本地直读；用一套代码做出“好看、能播、不卡”的个人媒体库。

> **路线更新（2026-11-17）**：执行顺序调整为“音乐优先”。先做 OpenList 音乐 MVP，验证架构与 UI；视频与各家网盘直连后置。执行方案见 [MyMedia-音乐优先-MVP-v0.2.md](./MyMedia-音乐优先-MVP-v0.2.md)。本文件保留为长期技术参考。

> **实施现状（2026-12-26 更新）**：本文是 2026-11-17 的规划稿，实际实现与部分选型已有出入；功能与验证状态以代码和 [apps/mymedia/README.md](../apps/mymedia/README.md) 为准。主要差异：
>
> - **播放内核**：只用 media_kit（libmpv）；fvp 对比没有做（是否放弃**待确认**）。
> - **媒体源**：最终实现为标准 WebDAV、SMB / CIFS（`dart_smb2` + 应用内回环 HTTP Range 桥接）与本地目录；OpenList 只通过其标准 WebDAV 入口（通常 `/dav`）接入，旧 OpenList API 适配器已弃用（数据库 v5 迁移会移除旧 OpenList 源及其索引）。百度 / 联通直连未做。
> - **Android 本地目录**：按共享存储路径读取（`READ_MEDIA_AUDIO` / `READ_MEDIA_VIDEO`），未实现 SAF `content://` 目录选择。
> - **视频**：已实现视频库（电影 / 剧集）、续播与继续观看、TMDB 刮削、libmpv / libass 字幕（含 PGS / SUP，依赖 `apps/mymedia/third_party` 的 libmpv 构建）与应用内更新。Android 上 HEVC / VP9 / AV1 走软件解码，只有 h264 / mpeg4 / mpeg2video / vp8 走 MediaCodec 硬解（原因见 apps/mymedia/README.md）。
> - **音乐**：播放用 just_audio，Windows / Linux 走 `just_audio_media_kit`；系统媒体会话用 audio_service（Android / macOS；Windows / Linux 未接）。
> - **未实现 / 后置**：离线缓存与下载、跨设备续播、HDR 直通与色调映射、PiP、SAF、桌面系统媒体键与 MPRIS / SMTC、播放列表 UI。
> - **分发方式**：实际为 Android split APK、macOS dmg、Windows Inno Setup exe、Linux tar.gz（不是第 3 节表中列的 MSIX / AppImage / AAB 等）；应用内更新走 GitHub Releases + 语义化版本比较（见 [发布与自动更新.md](./发布与自动更新.md)）。

---

## 0. 结论先行

### 推荐路线

| 维度 | 选择 |
|---|---|
| UI / 交互 | Flutter stable + 自研轻量设计系统（Material 3 定制） |
| 播放内核 | **media_kit（libmpv）** 为 v1 基线；P0 同期对比 **fvp（libmdk）**，按实测切换 |
| 网盘接入 | **OpenList 作为统一网关**（HTTP API + WebDAV），一个适配器覆盖百度、联通沃盘、阿里、夸克、115、天翼、123 等 |
| 本地接入 | 桌面直接读路径；Android 走 SAF（Storage Access Framework） |
| 状态 / 存储 | Riverpod 3 + go_router + drift(SQLite) + flutter_secure_storage |
| 交付 | P0 技术验证 2 周 → P1 MVP 6 周 → P2 增强 4 周；单人全职约 3 个月到可用 v1 |

### 三个关键判断

1. **播放器的胜负手是解码、字幕、seek、网络流，不是 UI 框架。** 不要自己造解码器，也不要用 WebView 的 `<video>` 去赌 MKV/HEVC/ASS。
2. **网盘直连是长尾泥潭。** 每家一套 OAuth、签名、风控、限速；OpenList 已经把这部分吃掉了，App 应优先做“OpenList 客户端”，而不是为每个盘写一套易碎的直连。
3. **UI 与播放内核必须解耦。** 用 `PlaybackEngine` 接口隔离 media_kit / fvp，换引擎不重写播放器页面。

### 最大的取舍（需要你确认）

Flutter 的代价是引擎常驻内存约 **80–120MB**，包体比原生大。目标做到：空闲 <150MB、1080p 硬解播放 <300MB、Android 单 ABI 包 <45MB。  
**如果硬指标是空闲内存 <80MB，Flutter 不达标，应改用 Qt 6/QML + libmpv**——资源更省，但开发周期和 Android 体验会明显变差。详见第 4 节。

---

## 1. 产品定位与范围

### 1.1 定位

个人 / 家庭媒体库播放器：把本地硬盘、NAS、网盘里的影视资源，用一个好看、快、稳定的客户端播起来。不绑定内容源，不做内容分发，不内置账号池。

典型场景：

- 手机上继续看昨晚在电脑上没看完的剧；
- 家里 NAS / OpenList 里的 4K 原盘，在 Windows / macOS 上直接播；
- 百度网盘、联通沃盘里的课程/电影，不下载先看；
- 出差时用酒店网络，弱网也能起播、能 seek。

### 1.2 功能分层

| 优先级 | 功能 |
|---|---|
| **Must（v1）** | 本地文件夹（桌面路径 / Android SAF）、OpenList（HTTP API + WebDAV）、目录浏览与当前目录搜索、播放/暂停/seek/音量/倍速/全屏/画面比例、内嵌字幕 + 同目录外挂字幕、音轨切换、字幕延迟/大小/位置、续播与历史、收藏、深/浅色主题、中英文、四端安装包 |
| **Should（v1.1–v1.2）** | 百度网盘直连（OAuth）、离线下载/缓存/断点续传、字幕编码识别（GBK）、字幕样式预设、进度缩略图、海报/NFO 读取、跨设备续播同步、自动更新 |
| **Could（v2+）** | 联通沃盘直连（不走 OpenList 时）、原生 SMB、DLNA/投屏、TV/遥控器模式、iOS、在线字幕搜索、TMDB/Bangumi 刮削、多用户 |

### 1.3 非目标

- 不做在线影视聚合、盗版资源站、直播；
- 不做 DRM（Netflix / Disney+ 等）；
- 不做转码服务器、不做社交；
- v1 不做全库自动刮削（避免启动扫描、元数据服务依赖和隐私问题）。

---

## 2. 关键技术判断

### 2.1 播放内核：libmpv 优先，libmdk 做对照

| | media_kit（libmpv） | fvp（libmdk） |
|---|---|---|
| 成熟度 | 高，Flutter 社区使用广，API 完整 | 较新，作者是 MDK/QtAV 作者，底层扎实 |
| 格式/字幕 | 极广；ASS/SSA、音轨/字幕轨、外挂字幕、HTTP 头都成熟 | FFmpeg 解封装 + libass；硬解默认开启；Dolby Vision 是亮点 |
| 音轨/字幕轨选择 | 明确支持 | 文档未完整覆盖，**P0 必须验证** |
| 资源占用 | 良好，缓存可调；Android 渲染路径需实测 | 宣称更低 CPU/GPU/内存；需实测 |
| 许可证 | Dart 层 MIT；随包 libmpv/FFmpeg 可能是 GPL/LGPL，需确认 | 仓库 BSD-3-Clause；libmdk 许可证需核实 |
| 平台 | Android/iOS/Windows/macOS/Linux | 同上 + HarmonyOS |

**决策**：v1 用 media_kit 保功能完整；P0 用同一组样片在 Android 低端机、Windows、macOS 上对比 fvp。若 fvp 通过门禁且资源明显更优，P2 切换，或 Android 单独用 fvp。两者都藏在 `PlaybackEngine` 后面。

### 2.2 网盘：OpenList 做聚合层

OpenList 是 AList 的社区治理分叉，独立部署（NAS / VPS / Docker），提供：

- HTTP API：`POST /api/auth/login` 拿 JWT；`/api/fs/list` 列目录；`/api/fs/get` 取 `raw_url`；
- WebDAV：`/dav`，可作为兼容兜底；
- 驱动覆盖：`baidu_netdisk`、`wopan`（联通沃盘/云盘）、`aliyundrive`、`quark_uc`、`115`、`189`、`123`、`thunder`、`weiyun`、`smb`、`webdav` 等。

这意味着：**App 只需要一个 OpenList 适配器，就能覆盖绝大多数网盘**。接口变更、签名、Cookie 刷新由 OpenList 社区吸收；App 不追着每家网盘改。

注意：

- OpenList 是 AGPL-3.0。App 只通过网络调用独立部署的服务端，通常不构成衍生作品（分发前仍建议法务确认）；若未来把 OpenList 内置进安装包，需要重新评估 AGPL 义务。
- OpenList 不绕过百度非会员限速。限速是账号/服务端策略，App 只能做预缓冲、缓存和清晰度选择。
- `wopan` 驱动是否覆盖你用的“联通网盘”账号，P0 用真实账号验证。

### 2.3 UI 框架：Flutter

- **Flutter**：四端一致、动画/手势/自绘能力强、迭代快；代价是引擎内存和包体。
- **Qt 6/QML**：资源最省、原生集成好；但开发效率、Android 生态、动效生态弱，招人/维护成本高。
- **Tauri / Electron**：WebView 对 MKV/HEVC/ASS/硬解支持不可控，播放器项目不建议。
- **Compose Multiplatform**：Android 很好，桌面端播放与生态仍弱。

结论：Flutter 是“精致 UI + 四端 + 开发效率”的最优解。资源目标靠懒加载、硬解、缓存上限、ABI 拆分达成，而不是换框架。

### 2.4 引擎抽象

UI 只依赖：

```dart
abstract class PlaybackEngine {
  Future<void> open(StreamInfo stream, {Duration startAt});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);
  Future<void> setVolume(double volume);
  Future<void> setAudioTrack(String id);
  Future<void> setSubtitleTrack(String? id);
  Future<void> addExternalSubtitle(Uri uri, {String? title});
  Stream<PlaybackState> get state;
  Future<Uint8List?> screenshot();
  Future<void> dispose();
}
```

`PlaybackState` 用 sealed class 表达 `idle / resolving / loading / playing / paused / buffering / ended / error`，UI 不猜状态。

---

## 3. 推荐技术栈

| 层 | 选型 | 说明 |
|---|---|---|
| UI | Flutter stable（Dart 3） | 移动端 Impeller；桌面走平台渲染后端；高刷适配 |
| 设计系统 | Material 3 定制 + 自研 token | 不直接套默认组件皮肤 |
| 状态 | Riverpod 3 | 每个 feature 一个 controller，避免全局大 provider |
| 路由 | go_router | 深链接、桌面多窗口预留 |
| 模型 | freezed + json_serializable | sealed state、copyWith |
| 播放 | media_kit 1.2.x + media_kit_video | 备选 fvp 0.40.x |
| 数据库 | drift + SQLite | 进度、源、目录缓存 |
| 网络 | dio + 拦截器 | 重试、鉴权、日志脱敏、超时 |
| 安全存储 | flutter_secure_storage | Keychain / Keystore / libsecret / DPAPI |
| 图片 | 自研 AuthImage + LRU 磁盘缓存 | 网盘缩略图需要带鉴权头，通用图片库不够 |
| 动画 | flutter_animate + 隐式动画 | 不引入重型动效引擎 |
| 桌面 | window_manager / tray_manager / hotkey_manager / launch_at_startup | 托盘、迷你窗、全局快捷键 |
| Android | file_picker(SAF) / wakelock_plus / audio_session / 原生 PiP 通道 | 分阶段做 |
| 日志 | logging + 本地滚动文件 | 默认不上报；可选 Sentry |
| 构建 | GitHub Actions 矩阵 | Android / Windows / macOS / Linux |
| 分发 | Windows MSIX/Inno、macOS dmg + notarize、Linux AppImage/Flatpak、Android APK/AAB | 签名与公证单独排期 |

> 版本号以 P0 锁定的 pub 最新稳定版为准；上面只表达选型，不锁死小版本。

> **实施现状（`apps/mymedia/pubspec.yaml`）**：UI 用 Flutter 3.50 + Dart 3.14，状态用 `flutter_riverpod` 3、路由 `go_router` 18、数据库 `drift` 2 + `drift_flutter`、网络 `dio` 5、安全存储 `flutter_secure_storage` 11、动画 `flutter_animate`、桌面 `window_manager`、文件选择 `file_picker`、权限 `permission_handler`、亮度 `screen_brightness`、包信息 `package_info_plus`、打开外部文件 `open_filex`。**没有引入**：`freezed` / `json_serializable`（模型是手写类）、`tray_manager` / `hotkey_manager` / `launch_at_startup`（无托盘、无常驻、无全局快捷键）、`wakelock_plus`（视频画面用 media_kit 的 `Video(wakelock: true)`）、`logging`（日志用 `debugPrint`）、独立图片缓存库（封面与 TMDB 海报各自落盘）。分发方式是 Android split APK、macOS dmg、Windows Inno Setup exe、Linux tar.gz，见 [发布与自动更新.md](./发布与自动更新.md)。

---

## 4. 备选方案对比

评分 1–5，5 最好；“资源”指内存/包体/CPU 综合。

| 方案 | 播放能力 | UI/动画 | 资源占用 | 四端一致 | 开发效率 | 生态/维护 | 结论 |
|---|---:|---:|---:|---:|---:|---:|---|
| **Flutter + libmpv（media_kit）** | 5 | 5 | 3.5 | 5 | 5 | 5 | **推荐基线** |
| Flutter + libmdk（fvp） | 4.5 | 5 | 5 | 5 | 4 | 4 | P0 对比，可能替换 |
| Qt 6/QML + libmpv | 5 | 4.5 | 5 | 3.5 | 3 | 5 | 资源优先时选它 |
| Tauri + mpv sidecar | 4 | 4.5 | 4 | 3 | 3.5 | 3 | 播放集成复杂，不推荐 |
| Compose Multiplatform | 3 | 4 | 3 | 3 | 3 | 3 | 桌面播放弱 |
| Electron + mpv | 4 | 4.5 | 1.5 | 5 | 4 | 4 | 资源不可接受 |
| 各端原生 | 5 | 5 | 5 | 1 | 1 | 4 | 成本 4 倍，个人项目不现实 |

**什么时候改选 Qt**：你把“空闲内存 <80MB、安装包 <30MB”列为不可妥协的硬指标，且能接受 Android 端体验和开发速度的下降。否则 Flutter 更合适。

**为什么不用 WebView/Electron 直接播**：浏览器内核的编解码器受平台/发行版限制，MKV、HEVC 10bit、ASS 字幕、音轨切换、HDR 都不可控；播放器不能把核心能力交给 WebView。

---

## 5. 总体架构

```
┌───────────────────────────── Flutter UI ─────────────────────────────┐
│  Home   Browse   Detail   Player   Downloads   Settings              │
│  设计系统 / 动效 / 手势 / 键盘 / 焦点                                  │
└──────────────────────────────────┬───────────────────────────────────┘
                                   │ Riverpod controllers
┌──────────────────────────────────▼───────────────────────────────────┐
│ Application                                                          │
│  SourceController  PlaybackController  DownloadController  Theme...   │
├──────────────────────────────────────────────────────────────────────┤
│ Domain                                                               │
│  MediaSource  PlaybackEngine  LibraryService  ProgressStore           │
│  ResolverCache  SourceRegistry  SyncService                           │
├──────────────┬───────────────┬───────────────┬───────────────────────┤
│ LocalSource  │ OpenListSource│ WebDavSource  │ BaiduSource (P2)      │
│ 路径 / SAF   │ API + WebDAV  │ 通用 WebDAV   │ OAuth + xpan          │
├──────────────┴───────────────┴───────────────┴───────────────────────┤
│ Infrastructure                                                        │
│  media_kit / fvp │ drift(SQLite) │ secure storage │ dio │ loopback    │
│                  │               │                │     │ proxy       │
└──────────────────────────────────────────────────────────────────────┘
```

### 播放主流程

```
用户点播放
  → PlaybackController.open(item)
  → SourceRegistry 找到对应 MediaSource
  → MediaSource.resolve(item) 返回 StreamInfo {uri, headers, expiresAt, supportsRange}
  → ResolverCache 缓存（TTL = min(expiresAt - 5min, 30min)）
  → PlaybackEngine.open(stream, startAt: 上次进度)
  → state 流驱动 UI（loading → playing / buffering / error）
```

### 失败恢复

```
播放中 403 / 410 / 链接过期
  → 暂停，标记 ResolverCache 失效
  → 重新 resolve（同一 item）
  → 用最后已知 position 重新 open
  → 仍失败：提示“链接已失效，请重试/重新登录”，不无限重试
```

限制：每个 item 30 秒内最多自动刷新 1 次；连续失败进入错误态。

---

## 6. 媒体源接入设计

### 6.1 统一适配器接口

```dart
abstract class MediaSource {
  String get id;
  SourceKind get kind;
  SourceCapabilities get capabilities;

  Future<MediaPage> list(String path, {String? cursor, int limit = 200});
  Future<MediaItem> stat(String path);
  Future<StreamInfo> resolve(MediaItem item);
  Future<List<SubtitleCandidate>> subtitles(MediaItem item);
  Future<List<MediaItem>> search(String keyword, {String? path});

  Future<void> dispose();
}

class StreamInfo {
  final Uri uri;
  final Map<String, String> headers;
  final DateTime? expiresAt;
  final bool supportsRange;
  final String? mimeType;
}

class SourceCapabilities {
  final bool canSearch;
  final bool canRange;
  final bool directLinkExpires;
  final int maxConcurrentStreams;
  final bool needsProxyForPlayback;
}
```

设计原则：

- 适配器是纯 Dart（除本地 SAF 外），可以用录制的 JSON 做单测；
- UI 不关心“百度/联通/OpenList”的差异，只关心 `MediaItem` 和 `StreamInfo`；
- 能力差异通过 `capabilities` 暴露，UI 据此隐藏/降级功能，而不是到处写 `if (kind == baidu)`。

### 6.2 本地源

- **桌面**：直接路径；支持文件夹、外接硬盘、网络挂载点（OS 已挂载的 SMB/NFS）。
- **Android**：SAF 选择目录树，持久化 URI 权限；用 `DocumentsContract` 列目录；播放时优先拿文件描述符（FD），拿不到或引擎不支持 `content://` 时走本地回环代理。
- **macOS**：v1 直接分发 dmg（非 MAS），避免沙箱对任意路径的限制；若未来上 MAS，改用 security-scoped bookmarks。
- **Windows**：注意长路径、盘符变化、UNC 路径；盘符失效时给出明确错误。

> **实施现状**：Android 未实现 SAF `content://` 目录选择，实际做法是让用户手动填本机路径，并在保存时申请 `READ_MEDIA_AUDIO` / `READ_MEDIA_VIDEO` 权限后按共享存储路径直读；桌面端按路径直读，`file_picker` 用于「浏览」选目录（macOS 已加 user-selected 只读沙盒权限）。

### 6.3 OpenList 源（核心）

两种模式，默认 A，失败降级 B：

**A. 原生 HTTP API（推荐）**

1. `POST {baseUrl}/api/auth/login`，body `{username, password, otp_code?}` → `data.token`；
2. 后续请求带 `Authorization`（具体格式以实例版本为准）；
3. `POST /api/fs/list`，body `{path, password, page, per_page, refresh}`；
4. `POST /api/fs/get`，body `{path, password}` → `data.raw_url`、`size`、`provider` 等；
5. 播放器直接打开 `raw_url`；需要时注入 `User-Agent / Referer / Cookie`。

**B. WebDAV 兜底**

- `{baseUrl}/dav` + Basic Auth；
- `PROPFIND` 列目录，`GET` + `Range` 播放；
- 适合 OpenList 版本较旧、或企业 WebDAV/NAS；功能少但稳定。

**工程要点**：

- `raw_url` 可能指向网盘直链，也可能指向 OpenList 代理（取决于驱动的“Web Proxy”设置）。对需要 Referer/Cookie、直链不稳定的盘，建议在 OpenList 侧开启 Web Proxy，App 拿到稳定的 OpenList URL。
- URL 有 TTL；缓存但不要长期持有；播放前预解析，播完即弃。
- 每个账号限制并发流（默认 2）；播放优先于下载。
- 对 403/429 做指数退避；不要并发狂刷登录接口。
- OpenList 的 token 过期 → 引导重新登录；可选“记住密码”存 keychain，默认关闭。

### 6.4 百度网盘直连（P2，可选）

仅在你不想部署 OpenList、或需要更深度的百度集成时做：

- 官方开放平台 OAuth（授权码 / 设备码模式），拿 `access_token` / `refresh_token`；
- 文件列表：`/rest/2.0/xpan/file?method=list`；
- 取播放地址：`/rest/2.0/xpan/multimedia?method=filemetas&dlink=1`；
- 播放时带 `access_token`，并按社区实践设置 `User-Agent: pan.baidu.com`（以实际接口为准）；
- 非会员限速是硬约束，不能绕过；高码率 4K 可能无法流畅播放，需要预缓冲或先缓存。

**建议**：v1 不做百度直连。百度通过 OpenList 已经能播，直连的边际价值低、维护成本高。P2 再评估。

### 6.5 联通沃盘 / 联通云盘

- OpenList 驱动目录中存在 `wopan`（联通沃盘/云盘）驱动，优先走 OpenList；
- P0 用真实账号验证：登录、列目录、`raw_url`、seek、限速、链接过期；
- 若 OpenList 驱动不可用，再考虑私有 API 直连：抓包逆向、Cookie/Token、风控，**高维护风险**，做成独立适配器 + 功能开关，不放进 v1 主路径；
- 不建议把“必须支持联通直连”作为 v1 的硬门槛。

### 6.6 WebDAV / SMB

- **WebDAV**：通用源，覆盖 NAS（群晖、威联通）、Nextcloud、坚果云等；v1 支持。
- **SMB**：v1 通过 OpenList 的 `smb` 驱动间接支持；原生 SMB（libsmb2 FFI）放 P3。这样避免在 v1 引入一套跨平台 SMB 栈。
- **FTP/SFTP**：同理，先走 OpenList；不单独做。

> **实施现状**：WebDAV 与原生 SMB 都已实现，是本项目当前的两类网络源（OpenList 只通过其标准 WebDAV 入口接入）。WebDAV 走 `PROPFIND` 深度 1 验证 + Basic 认证，可在源选项里忽略自签证书错误；SMB 通过 `dart_smb2`（libsmb2 FFI）连接，播放时由应用内回环 HTTP 服务按 `Range` 转发给播放器，思路与 6.7 一致（只服务 SMB，不是通用代理）。FTP/SFTP 仍未做。

### 6.7 本地回环代理（按需）

不是所有源都能被播放器直接打开。以下情况走 App 内置的 `127.0.0.1` HTTP 代理：

- Android `content://` URI，引擎不支持直接打开；
- 源需要 Cookie/Referer，而引擎的 header 注入不完整；
- 源不支持 Range，但播放器需要 seek；
- 需要把多个分片/加密流统一成一个 URL。

设计：

- 只绑定 `127.0.0.1`，随机端口 + 随机路径 token，防目录穿越；
- 支持 `Range`、`HEAD`、`Content-Length`；
- 可选的本地磁盘缓存（P2）；
- **本地文件优先直读**，代理只用于“不代理就播不了”的源，避免多一次拷贝。

### 6.8 源能力矩阵

| 源 | 列目录 | 搜索 | Range | 直链 TTL | 需要特殊头 | 备注 |
|---|---|---|---|---|---|---|
| 本地 / SAF | ✅ | 客户端过滤 | ✅ | 无 | 否 | SAF 可能走 FD/代理 |
| WebDAV | ✅ | 服务端/客户端 | ✅ | 无 | Basic Auth | 通用兜底 |
| OpenList API | ✅ | 视驱动 | 多数 ✅（视驱动） | 有 | 视驱动 | 首选网盘入口 |
| 百度直连 | ✅ | 有限 | ✅ | 短 | UA/Token | 限速，P2 |
| 联通 wopan | ✅ | 视驱动 | 多数 ✅（视驱动） | 有 | 视驱动 | 走 OpenList，P0 验证 |

### 6.9 URL 缓存、重试、并发

- **缓存**：`mediaKey → StreamInfo`，TTL 取 `min(expiresAt - 5min, 30min)`；离开播放器后不长期保留。
- **预解析**：播放下一集前 30 秒预解析 URL；列表滚动时不批量解析。
- **重试**：403/410/链接过期 → 失效缓存 → 重解析一次；网络超时 → 指数退避 2 次；登录失效 → 引导重新登录。
- **并发**：每账号信号量 2；下载与播放共享配额，播放优先。
- **日志**：URL 只记录 host + path 前缀，查询参数中的 token 全部脱敏。

---

## 7. 播放内核设计

### 7.1 引擎实现

```
packages/playback/
  lib/
    playback_engine.dart        // 接口 + 状态模型
    media_kit_engine.dart       // v1 默认
    fvp_engine.dart             // P0 对比 / 可选
    track_model.dart
```

media_kit 侧关键映射：

- `Media(uri, httpHeaders: headers)` 传鉴权头；
- `player.setAudioTrack(...)` / `setSubtitleTrack(...)`；
- 外挂字幕：`SubtitleTrack.uri(...)`；
- 截图：`player.screenshot()`；
- 高级参数通过 native player 的 `setProperty` 设置。

### 7.2 media_kit / libmpv 参数基线

| 参数 | 建议值 | 说明 |
|---|---|---|
| `hwdec` | `auto-safe` | 失败自动回软解；Android 需实测最佳值 |
| `cache` | `yes` | 网络流默认开缓存 |
| `demuxer-max-bytes` | 128–256 MiB | 低端机 128，桌面/4K 256 |
| `demuxer-max-back-bytes` | 32–64 MiB | 控制回退缓存 |
| `demuxer-readahead-secs` | 20–30 | 网盘弱网起播更稳 |
| `network-timeout` | 15 | 避免无限卡住 |
| `sub-auto` | `fuzzy` | 自动找同名字幕 |
| `audio-file-auto` | `fuzzy` | 外挂音轨 |
| `sub-codepage` | `auto` / `gb18030` | 中文字幕编码兜底 |
| `sub-ass-override` | `scale` | 允许用户调字号，同时保留 ASS 布局 |
| `target-colorspace-hint` | `yes` | 支持 HDR 直通时使用 |
| `tone-mapping` | `auto` | SDR 屏幕自动映射 |
| `video-sync` | `display-resample` | 减少抖动；低端机可关 |
| `interpolation` | `no` | 省电优先，不做补帧 |

低端 Android 预设：缓存 128MiB、关闭 `video-sync` 高级项、字幕渲染字号上限、禁用背景模糊。  
桌面/4K 预设：缓存 256MiB、开 HDR 直通、允许更好的缩放算法。

> **实施现状**：上表只有 `hwdec` 与缓存两项被显式设置，其余参数走 media_kit / libmpv 默认值。
>
> - 缓存：`MediaKitVideoEngine(bufferSize: 64 * 1024 * 1024)`，即 `demuxer-max-bytes` 取 64 MiB，不再按低端/桌面分档；没有 HDR 直通、色调映射、`video-sync`、`interpolation` 等预设。
> - `hwdec`：UI 不指定时用 media_kit 的平台默认（桌面为 `auto`；Android 为 `auto-safe`，模拟器下 media_kit 会强制成 `no`）；诊断面板的「用软件解码重开」会以 `hwdec=no` 重建引擎，只对当前会话生效。
> - **Android 额外限制**：`lib/playback/media_kit_video_engine.dart` 在引擎初始化后把 `hwdec-codecs` 覆盖为 `h264,mpeg4,mpeg2video,vp8`，即只有这四种 8-bit 编码走 MediaCodec，HEVC / VP9 / AV1 一律软解。原因是 media_kit 默认的 `hwdec-codecs=h264,hevc,mpeg4,mpeg2video,vp8,vp9,av1` 会落到 `mediacodec-copy`，而该路径只认 8-bit NV12，10-bit（TP10）HEVC/VP9/AV1 会花屏发绿。
> - 字幕：`libass: true`，Android 指定 `assets/fonts/NotoSansSC-Regular.ttf` 作为 libass 兜底字体；`sub-auto` / `sub-codepage` / `sub-ass-override` 未设置，外挂字幕匹配与 GBK 识别都还没做。

### 7.3 硬件解码矩阵

| 平台 | 首选 | 兜底 | 备注 |
|---|---|---|---|
| Windows | D3D11VA | 软解 | NVIDIA/Intel/AMD 驱动差异，需真机回归 |
| macOS | VideoToolbox | 软解 | Apple Silicon 优先 |
| Linux | VAAPI / NVDEC | 软解 | Wayland/X11、驱动碎片多，AppImage 内置 libmpv |
| Android | MediaCodec | 软解 | 机型差异最大；fvp/libmdk 可能更优，P0 对比 |

需要单独验证的样本：

- HEVC 10bit 4K、AV1、Dolby Vision（设备支持时）、H.264 High 10；
- 高码率 remux（60–100 Mbps）；
- 多音轨 + ASS 特效字幕；
- 外挂 GBK SRT。

**预期管理**：老设备播 4K HEVC 可能只能软解，发热/掉帧是硬件限制，不是 App 能完全解决的。UI 要给出“当前硬解/软解”状态和清晰度建议。

### 7.4 字幕

- 内嵌字幕轨：libmpv/libass 渲染，ASS 特效保留；
- 外挂字幕：同目录同名字幕自动匹配（`.srt/.ass/.ssa/.vtt`），支持手动选择；
- 编码：UTF-8 BOM / UTF-16 / GBK/GB18030 兜底；
- 样式：字号、颜色、描边、阴影、底部边距、延迟 ±；
- 字体：读取字幕附带的字体附件（ASS fonts）优先，缺失时回退系统字体；
- 双字幕：P3（mpv secondary subtitle 能力视版本）。

### 7.5 音频

- 音轨切换、音频延迟、音量增益；
- 倍速 0.25–4.0，保持音调（`setPitch`）；
- 直通（AC3/DTS/EAC3）P2：桌面 WASAPI/CoreAudio、Android AudioTrack 能力差异大，v1 先 PCM 下混，避免“没声音”；
- 音频焦点（Android）：来电/其他 App 播放时暂停或 duck；
- 后台音频：v1 只做前台视频 + PiP；通知栏/锁屏控制放 P2。

### 7.6 播放交互

移动端手势：

- 横滑：seek（带时间气泡）；
- 左竖滑：亮度；右竖滑：音量；
- 双击：播放/暂停（可配置为 ±10s）；
- 长按：2x 临时加速，松手恢复；
- 双指：缩放画面（fit/fill/crop）；
- 锁定：防误触。

桌面：

- 空格播放/暂停，←/→ ±5s，Shift+←/→ ±30s，↑/↓ 音量，F 全屏，Esc 退出，S 字幕，A 音轨；
- 鼠标悬停显示控制栏，滚轮调音量，双击全屏；
- 支持全局媒体键（P2）。

> **实施现状**：实际实现的桌面键位与上表不同——空格播放 / 暂停、`←` / `→` ±10 秒、`↑` / `↓` 音量 ±5%、`F` 全屏、`M` 静音、`Esc` 退出全屏（仅在已全屏时生效）；没有 Shift ±30 秒、S / A 快捷键，也没有全局媒体键。移动端手势已实现横滑 seek、左侧竖滑亮度、右侧竖滑音量与锁定，双击 / 长按加速 / 双指缩放未做。

通用：

- 自动隐藏 3 秒；点击画面切换控制栏；
- 进度条显示缓冲区间、章节标记（有章节时）；
- 记住每条媒体的音量/倍速/字幕语言偏好吗？v1 只记全局 + 字幕选择，避免状态爆炸。

### 7.7 后台与画中画

- Android PiP：原生 `PictureInPictureParams`，进入后台自动进入 PiP（可配置）；
- 桌面迷你窗：置顶小窗 + 播放控制，P2；
- 锁屏/通知控制：P2；
- 下载前台服务：P2。

### 7.8 fvp 门禁（P0 必须逐项打勾）

- [ ] 音轨切换、内嵌字幕轨切换；
- [ ] 外挂 SRT/ASS 加载与样式；
- [ ] HTTP headers（鉴权、Referer、UA）；
- [ ] HTTP Range seek、弱网缓冲；
- [ ] HDR / Dolby Vision 行为；
- [ ] Android PiP / 后台；
- [ ] 首帧、内存、CPU、功耗对比 media_kit；
- [ ] 许可证核实（fvp 仓库 BSD-3，libmdk 需确认）。

任一项不达标 → v1 继续 media_kit，fvp 只作为后续优化项。

---

## 8. UI / UX 设计系统

### 8.1 视觉方向：Midnight Cinema

- **基调**：近黑背景（#0A0A0C）+ 暖琥珀强调色（#E8B45A）+ 海报取色；
- **质感**：播放器控制层用一层克制的毛玻璃；列表页不用大面积模糊，避免低端机掉帧；
- **排版**：大标题 + 紧凑元信息；时间码用等宽数字；
- **原则**：内容（海报/画面）是主角，UI 退后；动效服务于空间关系，不炫技。

浅色主题：纸白背景 + 深墨文字 + 同一强调色；不是简单反色。

### 8.2 Design tokens

| Token | 值 |
|---|---|
| 背景 | `#0A0A0C` / 浅色 `#F7F5F0` |
| 表面 | 3 级表面色（比背景亮 3%/6%/9%），不用重阴影 |
| 强调 | 默认琥珀 `#E8B45A`；可按海报主色动态替换 |
| 成功/警告/错误 | 低饱和绿/琥珀/红，避免刺眼 |
| 圆角 | 8 / 12 / 16 / 24 |
| 间距 | 4pt 网格 |
| 字号 | Display 28/32、Title 20/24、Body 14/16、Caption 12 |
| 动效 | 快 120ms、标准 200ms、页面 280–320ms |
| 模糊 | 仅播放器覆盖层/底部 sheet；低端机关闭 |

> **实施现状（以 `apps/mymedia/lib/ui/theme.dart` 为准）**：实际配色已经按 FlClash 方向调整，与上表不同——深色背景 `#0D0E10`、表面 `#16171A` / `#1E2024`、强调色暖橙 `#FF8A3C`（浅色主题背景 `#F2F3F5`、表面 `#FFFFFF` / `#F7F8FA`、强调色 `#F97316`）；强调色不做海报取色动态替换。模糊（「液态玻璃」）是全局外观设置（无 / 标准 / 极致，默认标准），作用于导航栏、迷你播放器、顶栏按钮、菜单、表单抽屉与对话框，用 Flutter `BackdropFilter` + 自绘路径近似，内容卡片始终为实色。字体方面打包了 `assets/fonts/NotoSansSC-Regular.ttf`（主要给 Android 上的 libass 字幕做兜底），界面中文仍用系统字体。

字体：

- 中文用系统字体（PingFang SC / Microsoft YaHei / Noto Sans CJK），避免包体膨胀；
- 拉丁/数字可选打包一款 OFL 字体（如 Sora / Manrope）做标题和时间码；
- 若追求四端完全一致，再评估打包 Noto Sans SC 子集（+5–10MB）。

### 8.3 动效清单

- 海报 → 详情：Hero / 共享元素，320ms spring（damping 0.85）；
- 页面切换：fade-through 240ms；
- 底部 sheet：280ms spring；
- 播放器控制层：180ms fade + 8px 上移；
- 列表进入：stagger 20ms，最多 8 项，之后不延迟；
- 进度环/续播按钮：轻微 spring；
- 触感：seek 落点、切换音轨/字幕时轻触反馈；
- **降级**：跟随系统“减少动态效果”；播放中暂停非必要动画；低端机关闭模糊/视差。

### 8.4 页面结构

1. **首页**：继续观看（横向卡片）、最近播放、媒体源入口、添加源；
2. **浏览**：面包屑 + 列表/网格切换 + 排序 + 当前目录搜索；
3. **详情**（可选）：海报、文件名、大小/时长、音轨/字幕、播放/从上次继续、文件信息；
4. **播放器**：全屏、手势层、控制层、轨道面板；
5. **下载/缓存**：队列、进度、暂停/继续、存储占用；
6. **设置**：外观、播放、字幕、网络、源管理、隐私、关于；
7. **添加源向导**：选类型 → 填地址/账号 → 测试连接 → 选根目录 → 完成。

### 8.5 播放器线框

```
┌──────────────────────────────────────────────────────┐
│ ←   片名 · 第 3 集                          ⋯   ⛶   │
│                                                      │
│                                                      │
│                    [ 画面 ]                          │
│                                                      │
│                                                      │
│        ▶︎    ──────●──────────   12:34 / 45:00       │
│   ⏮10   ⏭10    音轨   字幕   倍速   比例   截图      │
└──────────────────────────────────────────────────────┘
```

- 顶部：返回、标题、更多（信息/截图/锁定）、全屏；
- 底部：播放/暂停、±10s、进度条、时间、音轨、字幕、倍速、比例；
- 右侧/底部 sheet：轨道列表、字幕样式、延迟调节；
- 播放中控制层 3 秒自动隐藏；点击画面唤出。

### 8.6 桌面与 Android 适配

**桌面**：

- hover 显示控制栏；键盘快捷键；窗口比例记忆；
- 托盘菜单：播放/暂停、最近播放、退出；
- 迷你播放器（置顶小窗）P2；
- 多窗口/多实例 P3。

**Android**：

- edge-to-edge、刘海/挖孔安全区、横竖屏；
- 手势导航冲突处理（底部横滑）；
- PiP；
- 保持屏幕常亮（播放时）；
- 耳机拔出暂停；
- 省电模式提示（可能限制后台）。

### 8.7 可访问性与国际化

- 对比度 ≥ 4.5:1；字幕默认高对比；
- 桌面/电视焦点顺序、键盘可达；
- 屏幕阅读器语义标签；
- 中英文文案外置（intl/arb），日期/时长本地化；
- 时区/24 小时制跟随系统。

---

## 9. 数据与状态

### 9.1 核心模型

```dart
class DriveAccount {
  final String id;
  final SourceKind kind;       // local / openlist / webdav / baidu / wopan
  final String label;
  final String? baseUrl;
  final String? username;
  final String secretRef;      // keychain key, 不存明文
  final DateTime createdAt;
}

class MediaItem {
  final String id;             // 稳定 key：accountId + (remoteId ?? path)
  final String accountId;
  final String path;
  final String name;
  final MediaKind kind;        // file / dir
  final int? size;
  final DateTime? mtime;
  final String? mimeType;
  final String? remoteId;      // 百度 fs_id / OpenList hash 等
  final Duration? duration;    // 已知时
}

class StreamInfo {
  final Uri uri;
  final Map<String, String> headers;
  final DateTime? expiresAt;
  final bool supportsRange;
}

class PlaybackProgress {
  final String mediaId;
  final String accountId;
  final String path;
  final String title;
  final Duration position;
  final Duration duration;
  final bool completed;
  final DateTime updatedAt;
}
```

### 9.2 SQLite 表

| 表 | 用途 | 索引 |
|---|---|---|
| `accounts` | 源/账号元数据（密钥只存 keychain 引用） | `kind` |
| `progress` | 续播、历史、继续观看 | `updatedAt`、`mediaId` |
| `favorites` | 收藏 | `mediaId` |
| `dir_cache` | 目录列表缓存（可选） | `accountId + path`、`fetchedAt` |
| `settings` | 少量结构化设置 | key |

v1 不做全库扫描，`dir_cache` 只缓存最近访问目录，TTL 5–15 分钟；退出可清。数据库目标 <10MB。

> **实施现状**：`SourceKind` 实际取值是 `demo / webdav / local / smb`（没有 `openlist` / `baidu` / `wopan`，OpenList 走 WebDAV）；`lib/data/app_database.dart` 当前 schema v5 的表是 `sources`、`tracks`、`videos`、`video_progress`、`favorites`、`playlists`、`playlist_items`、`settings`，没有 `accounts`、`progress`、`dir_cache` 三张表，音乐与视频各有一份进度表。全库扫描（音频 + 视频）已经做了，不再是「v1 不做全库扫描」；9.3 的跨设备续播同步仍未实现。

### 9.3 跨设备续播同步（Should）

不搭后端，利用用户自己的 WebDAV/OpenList：

- 在用户选择的同步目录写 `mymedia/progress-<deviceId>.json`；
- 每台设备只写自己的文件，避免冲突；
- 启动/进入首页时拉取其他设备文件，按 `updatedAt` 做 last-write-wins 合并；
- 只同步进度元数据，不同步账号密码/Token；
- 冲突/失败静默降级，不阻塞播放。

### 9.4 状态管理约定

- 每个 feature 一个 `Notifier`/`AsyncNotifier`；
- 播放状态是单一来源（`PlaybackController`），页面只订阅；
- 源列表、账号状态放 `SourceController`；
- 主题/设置放 `SettingsController`；
- 禁止在 widget 里直接 new 适配器或发请求。

---

## 10. 性能与资源预算

### 10.1 目标

| 指标 | 目标 | 说明 |
|---|---|---|
| 冷启动到可交互 | Android 中端 ≤1.5s；桌面 ≤1.0s | 不在启动时扫描全库/联网 |
| 空闲内存 | 桌面 ≤150MB；Android ≤120MB | Flutter 引擎 + 基础服务 |
| 1080p 硬解播放内存 | ≤300MB | 含 128MiB 缓存 |
| 4K 硬解播放内存 | ≤450MB | 含 256MiB 缓存 |
| 首帧 | 本地 ≤400ms；网盘 ≤2s（良好网络） | 预解析 + 预缓冲 |
| seek | 本地 ≤300ms；网盘 ≤1s | Range + 关键帧 |
| UI 帧率 | 60fps 保底，120fps 能力 | Impeller；播放中降动效 |
| Android 包体 | 单 ABI ≤45MB；AAB 按需 | split-per-abi |
| 桌面安装包 | ≤70MB | 含 libmpv/FFmpeg |
| 连续播放 | 2 小时无崩溃/无明显泄漏 | soak test |

> 这些是工程目标，不是承诺值；P0 会先测出真实基线，再反推预算。

### 10.2 优化手段

- **启动**：延迟初始化播放器/数据库迁移；首页只读本地进度，不联网；源连接按需建立；
- **播放器**：硬解优先；缓存上限分档；离开播放器立即释放解码器与缓存；
- **列表**：虚拟化；图片解码尺寸按显示尺寸；滚动时暂停海报加载；低端机关闭模糊；
- **图片**：LRU + 磁盘缓存上限（如 300MB）；网盘缩略图带鉴权，失败回退占位图；
- **网络**：HTTP/2（服务端支持时）、连接复用、Range 预取、失败退避；
- **包体**：`--split-per-abi`、tree-shake icons、字体子集、去除未用 native libs；
- **功耗**：硬解、`interpolation=no`、播放时降 UI 动效、避免高频轮询；
- **内存**：不缓存整库；大文件不读入内存；截图/缩略图及时释放。

### 10.3 测量

- Flutter DevTools：内存、帧时间、rebuild 计数；
- `integration_test` + 真机跑基准场景；
- 记录每次发版的首帧/内存/包体，防止回退；
- 基准设备：低端 Android（4GB 内存）、旗舰 Android、Windows 核显/独显、Apple Silicon Mac、Ubuntu Wayland。

---

## 11. 工程结构

### 11.1 目录

```
MyMedia/
  apps/
    mymedia/                 # Flutter 应用
      lib/
        app/                 # bootstrap、router、theme
        features/            # home / browse / detail / player / sources / downloads / settings
        core/                # 通用 widget、utils、extensions
      android/ ios/ macos/ windows/ linux/
  packages/
    media_domain/            # 纯 Dart 模型与接口（无 Flutter 依赖）
    media_sources/           # local / openlist / webdav / baidu / wopan
    playback/                # PlaybackEngine + media_kit/fvp 实现
    media_ui/                # 设计系统、组件、动效
  tool/                      # 脚本、样片清单、抓包/接口 fixture
  docs/                      # 方案、ADR、发版说明
```

单 App + 3 个本地 package 足够；不必一开始上 melos 微服务化。用 `melos` 只是方便多包脚本，可选。

> **实施现状**：没有拆本地 package，全部代码都在 `apps/mymedia/lib`，按目录分层：`app/`（app、router、shell、providers）、`core/`（文件名 / 视频名解析、格式化、ID）、`domain/`（纯 Dart 模型与接口）、`data/`（`sources/` 适配器、demo、drift DB、metadata、lyrics、TMDB、更新服务）、`playback/`（`JustAudioEngine`、`MediaKitVideoEngine`、media session）、`features/`（home / library / player / sources / settings / video）、`ui/`（设计 token、主题、通用组件）。`packages/` 与 `tool/` 未建立；`apps/mymedia/third_party/` 用于放 vendored 的 `media_kit_libs_*`（见其中的 README）。边界规则相应改为：`domain/` 不依赖 Flutter 和具体网盘，`data/` 不依赖 UI，`playback/` 只依赖 domain + Flutter，UI 不直接调用 just_audio / dio / drift，统一走 controller 与 service。

### 11.2 边界规则

- `media_domain` 不依赖 Flutter、不依赖具体网盘；
- `media_sources` 依赖 domain + dio，不依赖 UI；
- `playback` 依赖 domain + Flutter（渲染），不依赖具体源；
- `features` 只依赖 controller/domain，不直接调 dio/播放器原生 API；
- 跨层用接口，不跨层 import 实现。

### 11.3 测试

| 层级 | 内容 |
|---|---|
| 单测 | 适配器 JSON 解析、URL 缓存 TTL、进度合并、文件名/字幕匹配 |
| Widget/Golden | 设计系统、播放器控件、空状态/错误态、三档尺寸 |
| 集成 | 本地 HTTP fixture 播放、OpenList 沙箱、四端启动与播放 |
| 真机 | 硬解矩阵、弱网、后台/PiP、2 小时 soak |
| 混沌 | 403/410、Token 过期、超时、2Mbps、200ms 延迟、1% 丢包 |

### 11.4 CI

- GitHub Actions：`analyze` + `test` + 四端构建；
- Android：APK/AAB，签名 secrets；
- macOS：dmg + notarize（tag 时）；
- Windows：MSIX/Inno；
- Linux：AppImage；
- 产物保留 + 版本号/变更日志。

---

## 12. 安全、合规与许可证

### 12.1 安全

- Token/密码只进系统 keychain（Keychain / Keystore / libsecret / DPAPI），数据库只存引用；
- 日志脱敏：URL 查询参数、Cookie、Authorization 一律打码；
- TLS 默认严格校验；自建 OpenList 使用自签证书时，需用户显式开启并提示风险；
- 可选 App 锁（PIN/生物识别）；
- 备份默认不含密钥；导出日志前二次确认；
- 不内置账号池、不上传用户媒体库信息；遥测默认关闭，崩溃上报需 opt-in。

### 12.2 合规

- 网盘接入优先官方 API 或自建 OpenList；私有 API 逆向仅个人使用，存在 ToS 与失效风险，不承诺稳定性；
- 不绕过限速、不破解会员、不共享账号；
- 不提供内容搜索/下载源，只播放用户自己的文件；
- 应用商店上架时，隐私政策、权限说明、数据安全表要提前准备。

### 12.3 许可证（分发前必须核实）

| 组件 | 许可证 | 注意 |
|---|---|---|
| Flutter | BSD-3-Clause | 宽松 |
| media_kit Dart 层 | MIT | 宽松 |
| libmpv / FFmpeg 二进制 | GPL / LGPL（取决于构建） | 闭源分发需用 LGPL 构建、动态链接并附声明；GPL 构建则需开源相应部分 |
| fvp | BSD-3-Clause | 宽松 |
| libmdk | 待核实 | P0 确认 |
| OpenList | AGPL-3.0 | 独立服务端，App 仅网络调用；内置需重新评估 |
| 字体 | OFL / 系统字体授权 | 打包字体需确认商用许可 |

> 个人自用不涉及分发义务；一旦公开分发/上架，建议做一次许可证审查，或直接把 App 开源。

---

## 13. 里程碑与工期

### P0 · 技术验证（2 周）

目标：把“能不能”变成“确定能”，锁定引擎与源范围。

- [ ] Flutter 四端工程跑通（含 macOS 公证/Windows 签名的最小验证）；
- [ ] media_kit vs fvp：同一组样片，测首帧、内存、CPU、功耗、音轨/字幕切换、外挂字幕、HTTP 头、seek；
- [ ] OpenList：Docker 起服务，登录/列目录/`raw_url`/10GB 文件 seek/403 刷新；
- [ ] 百度：dlink 播放 + UA + seek，记录实际速度；
- [ ] wopan：真实账号验证（若你有联通账号）；
- [ ] Android：SAF 目录、`content://` 播放、PiP；
- [ ] 包体/内存/首帧基线；
- [ ] 许可证核查（libmpv/FFmpeg/libmdk）；
- [ ] 输出《P0 结论与选型决策》1 页。

**出口标准**：引擎选定；源范围选定；四端可安装；关键风险有结论。

### P1 · MVP（6 周）

- 设计系统 + 首页/浏览/播放器/设置；
- 本地源（桌面 + SAF）、OpenList（API + WebDAV 兜底）；
- 播放器核心：播放/暂停/seek/音量/倍速/全屏/画面比例；
- 字幕：内嵌 + 外挂 + 延迟/字号；音轨切换；
- 续播、历史、收藏；深浅色；中英文；
- 四端安装包 + CI。

**验收**：个人样本库 95% 可播；2 小时连续播放无崩溃；冷启动/内存/首帧达到预算；P0/P1 缺陷清零。

### P2 · 增强（4 周）

- 百度直连（可选）；
- 离线下载/缓存/断点续传/后台下载；
- 字幕样式预设、GBK 识别、海报/NFO；
- 进度缩略图；
- 跨设备续播同步；
- 自动更新；
- Android PiP/通知控制完善。

**验收**：离线可播；跨设备续播可用；弱网体验达标。

### P3 · 长期

联通直连（若不满意 OpenList）、原生 SMB、DLNA/投屏、TV/遥控器模式、iOS、在线字幕、TMDB/Bangumi 刮削、多用户、多窗口。

### 人力与成本（粗略）

| 项 | 估算 |
|---|---|
| 单人全职到 v1 | 12–14 周（P0 2 + P1 6 + P2 4 + 缓冲 2） |
| 单人业余（15h/周） | 7–9 个月 |
| 两人（Flutter + 原生/基础设施） | 7–8 周到 v1 |
| Apple Developer | $99/年 |
| Windows 代码签名（可选） | ¥1k–3k/年 |
| OpenList 服务器 | 自有 NAS 或 ¥30–60/月 VPS（可选） |
| 测试设备 | 建议一台低端 Android（4GB）+ 现有桌面设备 |

---

## 14. 风险与对策

| 风险 | 概率/影响 | 对策 |
|---|---|---|
| 网盘接口/风控变化 | 高/高 | OpenList 做缓冲层；适配器隔离；错误可恢复；功能开关 |
| 百度非会员限速 | 高/中 | 预期管理；预缓冲；本地缓存；建议用户用 OpenList/VIP |
| Android 硬解/功耗差异 | 中/高 | P0 真机矩阵；fvp 备选；按设备降级；显示硬解状态 |
| Linux GPU/驱动碎片 | 中/中 | VAAPI/NVDEC 矩阵；软解兜底；AppImage 内置 libmpv |
| Flutter 桌面细节（托盘/输入法/多窗口） | 中/低 | 成熟插件；P0 验证；必要时原生通道 |
| 包体/内存超预算 | 中/中 | split ABI、懒加载、缓存上限；若硬指标不满足则转 Qt |
| libmpv/FFmpeg 许可证 | 中/高 | 用 LGPL 构建/动态链接/开源；分发前审查 |
| 联通 wopan 驱动不稳定 | 中/中 | P0 验证；直连仅作可选；功能开关 |
| macOS 公证/沙箱 | 低/中 | 直接 dmg 分发；security-scoped bookmarks 预留 |
| 范围蔓延 | 高/高 | MVP 门槛；P3 backlog；每周 demo 砍需求 |

---

## 15. 待确认的三个决策

1. **是否接受“自建 OpenList”作为网盘主入口？**  
   接受 → v1 一个适配器覆盖百度/联通/阿里/夸克/115 等，成本和稳定性最好。  
   不接受 → 每个盘都要直连，工作量约 ×3，且接口变更需自己维护。

2. **播放引擎偏好：功能完整 vs 极致轻量？**  
   建议 P0 实测后定：media_kit 保功能，fvp 冲资源。若你要求 v1 就选一个不再改，默认 media_kit。

3. **v1 是否必须支持联通网盘？**  
   若 OpenList 的 `wopan` 能满足 → 不额外做；若必须独立直连 → 需要接受私有 API 的失效风险，单列里程碑。

---

## 16. 下一步（P0 清单）

```
1. 初始化 Flutter 四端工程 + CI 骨架
2. 接入 media_kit，跑通本地 4K HEVC + ASS 样本
3. 接入 fvp，同一组样本跑对比（首帧/内存/CPU/功耗/轨道切换）
4. Docker 起 OpenList，接一个测试账号，跑通 list/raw_url/seek
5. 百度 dlink 测试（可选，记录限速）
6. 联通 wopan 测试（若有账号）
7. Android SAF + content:// + PiP
8. 测包体/内存/首帧，写《P0 结论》
9. 锁定引擎与 v1 源范围，进入 P1
```

---

## 附录 A · 测试样片与设备矩阵

**样片**

- 1080p H.264 MP4（基线）
- 4K HEVC 10bit MKV（硬解/软解）
- AV1（MP4/WebM）
- Dolby Vision（设备支持时）
- 20–60GB 高码率 remux（seek/缓存）
- ASS 特效字幕 + 多字体
- GBK 编码 SRT
- 多音轨（AAC/AC3/DTS）
- 外挂音轨/字幕
- 损坏文件/无权限文件（错误态）

**网络**

- 本地千兆
- 2 Mbps 限速 + 200ms 延迟
- 1% 丢包
- 直链过期/403 模拟

**设备**

- 低端 Android（4GB 内存）
- 旗舰 Android
- Windows 核显 + 独显
- Apple Silicon Mac
- Ubuntu Wayland + X11

---

## 附录 B · 调研依据

- media_kit（pub.dev）：https://pub.dev/packages/media_kit
- media_kit（GitHub）：https://github.com/media-kit/media-kit
- fvp（pub.dev）：https://pub.dev/packages/fvp
- fvp（GitHub）：https://github.com/wang-bin/fvp
- OpenList（GitHub）：https://github.com/OpenListTeam/OpenList
- OpenList 驱动列表：https://github.com/OpenListTeam/OpenList/tree/main/drivers
- OpenList API 文档：https://doc.oplist.org/api/apidocs
- 百度网盘开放平台：https://pan.baidu.com/union/doc/

> 版本、接口字段与许可证以 P0 实际拉取的代码/文档为准；本方案中的“待验证”项不要当成既定事实。
