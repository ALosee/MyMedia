# MyMedia 音乐优先 MVP · 执行方案 v0.2

**日期**：2026-11-17  
**结论**：可行，而且推荐。先把「OpenList 音乐播放 + 曲库 + 精美 UI + 四端」做成一个完整的垂直切片，再回到视频和各家网盘直连。  
**范围**：只接 OpenList（百度/联通通过 OpenList 的驱动间接受支持，不做 App 内直连）；不做视频。

> **实施现状（2026-12-26 更新）**：本文是 2026-11-17 的规划稿，实际实现已超出“只接 OpenList、不做视频”的初始范围；功能与验证状态以 [apps/mymedia/README.md](../apps/mymedia/README.md) 为准。主要差异：
>
> - **媒体源**：标准 WebDAV、SMB / CIFS、本地目录 + 演示源；OpenList 通过其标准 WebDAV 入口接入，旧 OpenList 适配器已弃用（数据库 v5 迁移会移除旧 OpenList 源）。
> - **媒体会话**：直接使用 audio_service（Android / macOS），不是 `just_audio_background`；Windows / Linux 未接系统媒体会话。
> - **视频**：已实现（media_kit / libmpv），见 apps/mymedia/README.md。
> - **测试**：当前 `flutter test` 131 个测试通过（2026-12-26）。
> - 以下 2026-11-17 的实施状态保留为历史记录。

> **实施状态（2026-11-17，历史记录）**：M0 骨架已创建于 `apps/mymedia`，包含四端 Flutter 工程、演示曲库、OpenList 适配器、just_audio 播放、drift 曲库、Now Playing / 歌词 / 队列 UI。运行方式与当前限制见 `apps/mymedia/README.md`。  
> M0 实际使用 `just_audio_background`（audio_service 的简化封装）覆盖 Android/macOS 后台会话；Linux MPRIS 与 Windows SMTC 放到 M1，再评估是否直接接入 `audio_service`。  
> 已通过：`flutter analyze` 0 issues、38 个测试、macOS Keychain 集成测试、macOS debug 构建/启动、Android debug 与 release split 构建（单 ABI 20.9–24.3MB）。
>
> Android 16 arm64 模拟器已安装 release 包并验证后台播放通知（通知栏暂停/继续）；期间修复了 release 资源裁剪移除 audio_service 控制图标、导致通知无法创建的问题（`android/app/src/main/res/raw/keep.xml`）。  
> UI 已参考 FlClash 调整为中性表面 + 卡片 + 橙色强调；全局关闭 Ink 水波纹，Tab 即时切换，播放器 / 详情 / 弹窗使用克制的场景动画。macOS 标题栏已融入内容区，首页标题栏固定；移动端底栏为悬浮胶囊，带按压放大、透镜弹簧跟随、速度拉伸 / 刹车压缩与越界橡皮筋；更多菜单按 prism_ui 的 platter 时序从按钮液滴长成胶囊再收成卡片，带 dip 与角度弹簧，按钮液滴与卡片通过 goo 颈部融合。液态玻璃改为全局外观设置（无 / 标准 / 极致）：导航栏、迷你播放器、顶栏按钮、菜单、表单抽屉和对话框一起切换，内容延伸到浮动层下方；内容卡片保持实色。首页顶栏改为播放列表按钮，移动端底部抽屉、桌面右侧抽屉；首页播放键与播放列表按钮使用 FlClash ElasticPress 同参数弹簧按压，曲库标题右侧 tag 改为同一弹簧播放列表按钮。曲库曲目置首，歌曲更多菜单复用这套玻璃菜单；移动端添加 OpenList 改为底部表单抽屉，迷你播放器改为浮动圆角卡片；远程元数据改为首次播放时自动读取。动效按 prism_ui 的行为重写，未引入 GPL 依赖；玻璃为 Flutter 原生近似，不使用其自定义 shader。

---

## 0. 一句话判断

音乐优先不是“缩水版”，而是把风险拆开：

- 音乐 MVP 会验证 **源抽象、URL 解析、缓存、播放器状态、曲库索引、元数据、后台播放、设计系统、四端打包**——这些是视频阶段约 70% 的地基。
- 视频的硬解、字幕、PiP、HDR、渲染路径是另一组独立风险，后置更稳。
- UI 效果可以先完整呈现：音乐的场景（封面、Now Playing、歌词、队列）比视频更适合展示设计系统与动效。

### 要提前知道的代价

1. **音乐有自己的硬骨头**：后台播放/系统媒体控制、远程音频标签/封面/歌词、曲库扫描与索引。这些不比视频简单，只是更容易分阶段。
2. **总工期不一定更短**：音乐 MVP 约 8–11 周，视频约 6–8 周，合计可能和原计划 12–14 周持平甚至略长；换来的是更早看到完整效果、更低的技术不确定性。
3. **音乐容易做上瘾**：均衡器、刮削、CarPlay、DSD、歌词特效会无限期推迟视频。必须设硬门槛：M2 结束就冻结音乐功能，进入视频。

---

## 1. 音乐 MVP 范围

### Must（v0.1 音乐版）

- OpenList 源：地址、账号、2FA、测试连接、选择音乐根目录；
- 曲库：扫描、增量更新、专辑/艺术家/曲目视图、搜索、排序；
- 播放：播放/暂停、上一首/下一首、seek、音量、随机、循环、队列；
- 后台播放 + 通知栏/锁屏控制（Android/macOS/Linux；Windows 尽力）；
- 元数据：MP3 ID3v2、FLAC Vorbis、OGG/Opus；封面；LRC 歌词；
- 收藏、本地播放列表；
- 迷你播放器 + 全屏 Now Playing；
- 深/浅色主题、中英文、四端安装包；
- 基础错误处理：链接过期、401、网络失败、格式不支持。

### Should

- M4A/AAC 标签（faststart 优先，失败回退文件名）；
- 桌面托盘/媒体键、MPRIS/SMTC；
- 无缝播放（gapless）——桌面可能受限，作为增强；
- 队列持久化、上次播放恢复；
- 封面主色提取、动态主题；
- 歌词滚动、点击跳转；
- 播放列表 M3U 导入/导出；
- 已解析元数据/封面缓存（不缓存音频）。

### Not now

- 视频、字幕、PiP、HDR；
- 百度/联通/其他网盘直连；
- 在线歌词/刮削、Last.fm、均衡器、交叉淡入淡出、ReplayGain；
- Android Auto/CarPlay、多用户、DLNA、TV、iOS。

> 本地音频可以作为“测试源/离线源”保留，但不是 MVP 的主路径；主路径是 OpenList 流式播放。

---

## 2. 技术选型（相对 v0.1 的变化）

| 层 | v0.2 选择 | 理由 |
|---|---|---|
| 播放 | **just_audio + audio_service** | 音乐生态成熟；后台/通知/锁屏/队列有现成方案 |
| 桌面播放 | **just_audio_media_kit**（Windows/Linux，底层 media_kit/libmpv） | 复用未来视频的 libmpv 生态；格式覆盖好 |
| 媒体会话 | audio_service（Android/macOS/Linux 经 `audio_service_mpris`）；`smtc_windows`（Windows） | 四端系统集成 |
| 元数据 | **audio_metadata_reader**（纯 Dart）+ HTTP Range 临时文件 | 支持 MP3/FLAC/M4A/OGG/Opus/APE 等；但只读本地 File |
| 曲库 | drift/SQLite：tracks/albums/artists/playlists | 音乐需要索引，不只是目录浏览 |
| UI | 复用 v0.1 设计系统 | 不重做视觉语言 |
| 源 | **OpenList only** + 可选 Local | 先验证一个适配器 |
| 视频 | 暂不引入 | 后续用 media_kit 视频引擎 |

> **实施现状（2026-12-26）**：上表只有「播放 just_audio + audio_service」「桌面播放 just_audio_media_kit」「元数据 audio_metadata_reader + Range 临时文件」「曲库 drift/SQLite」按原计划落地。其余差异：源改为标准 WebDAV / SMB / 本地目录（OpenList 走其 `/dav`）；媒体会话只用了 `audio_service`（Android / macOS），`audio_service_mpris` 与 `smtc_windows` 未引入；视频已引入 media_kit（libmpv）并做到视频库 + TMDB 刮削；元数据仍走 `audio_metadata_reader` + `dart:io` `HttpClient` 的 Range 请求（本地文件直接读），未做单独缓存层。同步状态实际是 `sources / tracks / videos / video_progress / favorites / playlists / playlist_items / settings` 八张表，没有单独的 `albums` / `artists` 派生表。

### 为什么不用 media_kit 直接做音乐？

可行，而且和未来视频统一；但后台/媒体会话/通知需要自己包 `audio_service`，工作量和风险更高。just_audio 在音乐场景更省事。

用 `AudioEngine` 接口隔离：P0 若发现桌面 gapless/格式问题严重，再换 media_kit audio，UI 不返工。

### just_audio 的坑（P0 必须验证）

- Windows/Linux 需要额外实现包；`just_audio_media_kit` 的 gapless 是实验性的，且页面显示约 19 个月未发版（截至调研）。
- 带 HTTP headers 时，部分平台会走本地代理，Android/iOS/macOS 需要处理 cleartext/本地回环配置；可尝试 `useProxyForRequestHeaders: false` 走原生 header（行为视平台）。
- 桌面后台/媒体键不是 audio_service 全覆盖，需要单独适配。
- 不同平台底层不同（ExoPlayer / AVPlayer / libmpv），格式与 seek 行为要用样片逐一验证。

---

## 3. 架构（在 v0.1 上做减法）

```
UI: Home / Library / Album / Artist / NowPlaying / Queue / Playlists / Sources / Settings
  ↓
Controllers: LibraryController · AudioPlaybackController · QueueController · SourceController
  ↓
Domain: MediaSource · StreamInfo · Track · Album · Artist · Playlist
        AudioEngine · MetadataService · MediaSessionAdapter
  ↓
Infra: OpenListSource · LocalSource · JustAudioEngine
       AudioServiceAdapter · MprisAdapter · SmtcAdapter
       MetadataReader · Drift(SQLite)
```

### 关键规则（防止视频阶段返工）

1. `MediaItem` 从第一天带 `MediaType { audio, video, image, folder }`，不要只建 `Track` 模型；视频后置，但模型不返工。
2. `MediaSource` 与 v0.1 相同：`list / stat / resolve / search`；OpenList 适配器返回音频文件，未来自然返回视频。
3. `AudioPlaybackController` 独立于未来的 `VideoPlaybackController`；共享 `ResolverCache`、`MediaSource`、设计系统。
4. UI 不出现 just_audio 类型；只依赖 `Track` / `PlaybackState` / `QueueItem`。
5. `MediaSessionAdapter` 做平台抽象，**队列/播放状态以自研 controller 为唯一事实来源**，audio_service 只做系统会话适配。这样 Windows 不依赖 audio_service。
6. `MetadataService` 抽象：`read(MediaItem) -> TrackMetadata`；先做远程 Range + 临时文件，后续可换本地缓存/服务端解析。

---

## 4. 关键流程

### 4.1 添加 OpenList 源

```
输入 baseUrl / 用户名 / 密码（可选 OTP）
→ POST /api/auth/login → token
→ 存 token 到 keychain
→ 测试连接：/api/fs/list 根目录
→ 选择音乐根目录（如 /Music）
→ 保存源与根目录
```

### 4.2 扫描曲库

```
选定根目录
→ 递归 /api/fs/list（分页、并发 2–3）
→ 过滤音频扩展名：mp3 / flac / m4a / ogg / opus / wav / ape
→ 写入 tracks（path + size + mtime 作为增量键）
→ 元数据解析（首次播放时懒解析；失败回退文件名，不阻塞播放）
→ 封面/歌词 sidecar 发现
→ 进度 UI + 可取消
→ 增量：跳过未变化，删除已消失，更新移动/重命名
```

### 4.3 播放

```
点击曲目
→ OpenList resolve → raw_url + headers + expiresAt
→ AudioEngine.load(StreamInfo, startAt)
→ MediaSessionAdapter 更新通知/锁屏/MPRIS/SMTC
→ 队列由 QueueController 维护；下一首提前 resolve
→ 403/401 → 失效缓存、重解析、从当前位置重开（30 秒内最多 1 次）
```

### 4.4 元数据 / 封面 / 歌词

```
按扩展名决定抓取范围：
  MP3/FLAC/OGG/Opus：Range 取前 4–8MB → 临时文件 → audio_metadata_reader
  M4A：优先前 8MB（faststart）；失败再试文件尾部；仍失败回退文件名
→ 标题/艺术家/专辑/音轨号/时长/封面 → SQLite + 封面磁盘缓存
→ 封面回退：同目录 cover.jpg / folder.jpg / front.jpg / album.jpg
→ 歌词：同目录同名 .lrc；解析时间轴；无歌词则显示“暂无歌词”
→ 元数据解析失败不阻塞播放，标记 metadataState=failed，稍后重试
```

### 4.5 链接过期 / 网络错误

- 播放前检查 `expiresAt`，过期则重新 resolve；
- 播放中 403/410 → 暂停、失效缓存、重解析、seek 回原位置；
- 网络超时 → 重试 2 次，指数退避；
- 登录失效 → 引导重新登录，不静默失败。

---

## 5. 曲库与元数据细节

### 5.1 支持格式（v0.1）

| 格式 | 标签 | 封面 | 备注 |
|---|---|---|---|
| MP3 | ID3v2 | ✅ | 最常见，优先支持 |
| FLAC | Vorbis Comment | ✅ | 无损主力 |
| OGG/Opus | Vorbis Comment | ✅ | 流媒体友好 |
| M4A/AAC | iTunes atoms | ✅（尽力） | moov 位置影响远程解析 |
| WAV | 有限 | ❌ | 按文件名 |
| APE | APE Tag | ✅ | 视库大小，P1 |

### 5.2 专辑/艺术家归类

- 优先用标签：`album`、`albumartist`、`artist`、`tracknumber`、`discnumber`、`year`；
- 缺标签时回退：父目录名 = 专辑，文件名 = 标题，目录结构 = 艺术家；
- 合辑（Compilation）先按 `albumartist` 聚合，P2 再做精细规则；
- 同名专辑不同目录：默认合并，提供“按文件夹拆分”设置（P2）。

### 5.3 搜索

- v0.1 用 SQLite `LIKE`（标题/艺术家/专辑/文件名），配合索引；
- 数据量上来后换 FTS5；
- 不做跨源全局搜索（只有 OpenList 一个源）。

### 5.4 播放列表

- 本地 SQLite：`playlists` + `playlist_items`；
- 支持新建/重命名/删除/拖拽排序；
- M3U 导入/导出 P1；
- 收藏是特殊的系统播放列表。

---

## 6. 四端系统集成

| 平台 | 后台播放 | 系统媒体控制 | 关键注意 |
|---|---|---|---|
| Android | audio_service 前台服务 | 通知栏、锁屏、耳机键、蓝牙 | `POST_NOTIFICATIONS`（13+）、`FOREGROUND_SERVICE_MEDIA_PLAYBACK`（14+）、音频焦点 |
| macOS | audio_service / Now Playing | 控制中心、媒体键 | 网络 entitlement；非 MAS 分发避免沙箱路径问题 |
| Windows | 应用驻留托盘 | `smtc_windows`（SMTC） | audio_service 不支持 Windows；SMTC 包较旧，必要时自写原生插件 |
| Linux | 应用驻留托盘 | MPRIS（`audio_service_mpris`） | 桌面环境差异；Wayland/X11 都要测 |

桌面通用：

- 关闭窗口 → 最小化到托盘（可配置为退出）；
- 单实例；
- 媒体键/全局快捷键（P1）；
- 托盘菜单：播放/暂停、上一首/下一首、显示主窗口、退出。

移动端通用：

- 耳机拔出暂停；
- 来电/其他音频焦点 → 暂停或 duck；
- 通知栏封面/标题/艺术家/进度；
- 锁屏控制；
- 省电模式提示。

> 如果 Windows SMTC 适配成本过高，v0.1 可以先保证“后台播放 + 托盘控制”，把系统媒体键放 P1；不要为此阻塞 MVP。

> **实施现状（2026-12-26）**：上表只有 Android 与 macOS 两行的「audio_service」部分落地（`lib/playback/media_session.dart` 在 Android / iOS / macOS 走 audio_service，其余平台用 `NoopMediaSession`）。Windows / Linux 的系统媒体会话（`smtc_windows`、`audio_service_mpris`）、桌面托盘常驻、单实例、媒体键、耳机拔出暂停、来电 duck 都还没做；桌面端目前就是普通窗口，关闭即退出。

---

## 7. UI / UX

> **M0 视觉调整**：参考 FlClash 的中性表面、卡片式布局、侧栏 / 底部导航与 Pill Tabs，强调色改为暖橙；关闭 Ink 水波纹。Tab 切换即时，Now Playing / 专辑详情 / 弹窗使用克制的场景动画，侧栏和底栏有滑动指示器。原 Midnight Cinema 方向保留为备选。
>
> **Now Playing 调整（2026-11-19）**：移动端改为 Spotify 式沉浸布局——向下收起、播放来源 / 艺术家居中、大幅封面、当前歌词行、歌名右侧收藏、放大的控制区与弹簧播放键；队列 / 歌词 / 歌曲信息收进右上角更多菜单并复用 FlClash 容器过渡。收起时使用整页下滑过渡并关闭移动端共享封面 Hero，避免封面槽闪空。桌面端参考网易云：左侧大封面，右侧标题 / 专辑 / 歌手与居中滚动歌词，底部贯穿内容区的进度条和控制栏；播放列表与歌曲信息提升为右上角一级按钮，不再使用二级菜单。

### 7.1 视觉方向：Midnight Cinema · Music Edition

- 近黑背景 + 暖琥珀强调色；**专辑封面是主角**；
- 从封面提取主色，驱动 Now Playing 的背景光晕/强调色；
- 毛玻璃只用于 Now Playing/队列 sheet 和更多菜单这类小面积浮层；列表页不用大面积模糊；
- 排版：大封面、大标题、紧凑元信息；时间码等宽数字；
- 不做 Spotify/Apple Music 的翻版：用“封面光晕 + 物理感动效”做记忆点。

### 7.2 页面

1. **Home**：最近播放、最近添加、播放列表、源入口；
2. **Library**：专辑 / 艺术家 / 曲目 三个 tab；排序与搜索；
3. **Album**：封面、播放全部、曲目列表；
4. **Artist**：头像/封面、专辑、曲目；
5. **Now Playing**：全屏封面、模糊背景、标题/艺术家、进度、控制、音量、队列、歌词、收藏；
6. **Queue**：底部 sheet，拖拽排序、移除、下一首播放；
7. **Lyrics**：滚动歌词，当前行高亮，点击跳转；
8. **Playlists**：列表 + 详情；
9. **Sources**：OpenList 配置、测试连接、根目录；
10. **Settings**：外观、播放、缓存、源、隐私、关于。

### 7.3 布局

**移动端**

```
┌──────────────────────────────┐
│  Home / Library / Search ... │
│                              │
│        内容区                │
│                              │
├──────────────────────────────┤
│ [封面] 歌名 · 歌手      ▶  ⏭ │  ← 迷你播放器
├──────────────────────────────┤
│  Home   Library   Search  Me │
└──────────────────────────────┘
```

**桌面端**

```
┌──────────┬────────────────────────────┬──────────────┐
│ 侧边栏    │ 主内容（专辑/曲目/搜索）    │ Now Playing  │
│ Home     │                            │ [大封面]      │
│ Library  │                            │ 歌名/歌手     │
│ Playlists│                            │ 进度/控制     │
│ Sources  │                            │ 队列/歌词     │
└──────────┴────────────────────────────┴──────────────┘
```

### 7.4 动效

- 迷你播放器 → Now Playing：封面共享元素 + 320ms spring；
- 封面光晕随主色渐变，但只做 1–2 层，低端机可关；
- 歌词行切换：200ms 淡入/上移；当前行高亮；
- 队列 sheet：280ms spring；
- 专辑网格 hover：轻微 scale + 阴影（桌面）；
- 播放/暂停图标 morph；
- 尊重系统“减少动态效果”；播放中降低非必要动画。

### 7.5 性能细节

- 封面按显示尺寸解码，不加载原图；
- 模糊背景用 32×32 低分辨率放大，避免 GPU 重模糊；
- 主色提取结果缓存；
- 列表虚拟化；滚动时暂停封面加载；
- 低端机关闭模糊/光晕，保留颜色。

---

## 8. 数据模型（SQLite）

```sql
tracks(
  id TEXT PRIMARY KEY,          -- accountId + path 的稳定 hash
  account_id TEXT NOT NULL,
  path TEXT NOT NULL,
  size INTEGER,
  mtime INTEGER,
  title TEXT,
  artist TEXT,
  album TEXT,
  album_artist TEXT,
  track_no INTEGER,
  disc_no INTEGER,
  year INTEGER,
  duration_ms INTEGER,
  format TEXT,
  bitrate INTEGER,
  sample_rate INTEGER,
  cover_key TEXT,
  metadata_state TEXT,          -- pending / ok / failed
  last_seen_at INTEGER,
  UNIQUE(account_id, path)
);

albums(
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  album_artist TEXT,
  cover_key TEXT,
  year INTEGER,
  track_count INTEGER
);

artists(
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL
);

playlists(
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  created_at INTEGER,
  updated_at INTEGER
);

playlist_items(
  playlist_id TEXT NOT NULL,
  track_id TEXT NOT NULL,
  position INTEGER NOT NULL,
  PRIMARY KEY (playlist_id, track_id)
);

favorites(track_id TEXT PRIMARY KEY, added_at INTEGER);

scan_state(
  account_id TEXT NOT NULL,
  root_path TEXT NOT NULL,
  last_scan_at INTEGER,
  cursor TEXT,
  PRIMARY KEY (account_id, root_path)
);

play_queue(id INTEGER PRIMARY KEY, track_id TEXT, position INTEGER);

settings(key TEXT PRIMARY KEY, value TEXT);
```

索引：`tracks(account_id,path)`、`tracks(album)`、`tracks(artist)`、`playlist_items(playlist_id,position)`。

> 为了 MVP 速度，`tracks` 里直接存 album/artist 文本，`albums/artists` 作为派生表；后续需要更复杂的合辑/多艺术家再规范化。

---

## 9. 性能与缓存

| 指标 | 目标 |
|---|---|
| 冷启动到可交互 | ≤1.5s |
| 1,000 首扫描 | 良好网络下 2–3 分钟内完成，可后台继续 |
| 播放起播 | 良好网络 ≤1s；弱网先出 loading + 预缓冲 |
| 空闲内存 | ≤150MB |
| 封面缓存 | 磁盘 LRU 300MB |
| 元数据缓存 | SQLite，避免重复解析 |
| 列表滚动 | 60fps；低端机不掉帧 |

手段：

- 扫描并发 2–3，批量写库，UI 不阻塞；
- 元数据懒解析：先出文件名，标签解析完再更新 UI；
- 封面只缓存缩略图，原图按需；
- 队列/进度持久化，启动恢复上次状态；
- raw_url 缓存 TTL，播放前检查过期；
- 不缓存音频（P2 再做离线下载）。

---

## 10. 里程碑

### M0 · 技术验证（2 周）

- OpenList 登录/列目录/`raw_url`；
- just_audio 在四端播放 MP3/FLAC；
- Android 后台通知/锁屏（通知栏已在 API 36 模拟器验证，锁屏待真机）；
- macOS Now Playing；Linux MPRIS；Windows SMTC（可降级为托盘）；
- 远程元数据 Range 解析 + 封面 + LRC；
- Flutter 四端 shell + 设计 token；
- 测首帧/内存/包体。

**出口**：四端能从 OpenList 播一首 50MB FLAC；Android 通知栏可控；封面/标签正常；无阻塞项。

### M1 · 音乐 MVP（4–6 周）

- 源配置向导；曲库扫描/增量/索引；
- 专辑/艺术家/曲目；搜索；收藏；播放列表；
- Now Playing、队列、迷你播放器、歌词；
- 后台播放与系统媒体控制；
- 四端安装包 + CI。

**出口**：1,000 首曲库可用；连续播放 2 小时无崩溃；60fps；设计走查通过。

### M2 · 打磨（2–3 周）

- 动效、封面主色、桌面布局、媒体键/托盘；
- gapless（若可行）、错误态、弱网体验；
- 性能与包体优化；
- 发音乐 v0.1 tag。

**出口**：冻结音乐功能，进入视频阶段。

> 总周期约 8–11 周。硬门槛：M2 后不再加音乐功能（除非 P0 bug）。

---

## 11. 风险与对策

| 风险 | 概率/影响 | 对策 |
|---|---|---|
| 四端后台/媒体会话碎片化 | 高/高 | 抽象 `MediaSessionAdapter`；Android/macOS/Linux 用 audio_service，Windows 用 SMTC；预算 1–2 周 |
| 远程元数据解析不稳 | 高/中 | 先支持 MP3/FLAC/OGG；M4A 尽力；失败回退文件名；懒解析 + 缓存 |
| just_audio 桌面后端/gapless | 中/中 | P0 实测；保留 `AudioEngine` 接口；必要时桌面换 media_kit audio |
| 曲库扫描规模/性能 | 中/中 | 增量、分页、并发 2–3、可取消、先出部分结果 |
| UI 范围蔓延 | 高/高 | Must 清单 + M2 冻结；均衡器/刮削/CarPlay 全部后置 |
| OpenList 驱动/限速 | 中/中 | 错误可恢复；预解析；不承诺绕过限速 |
| Windows SMTC 包较旧 | 中/低 | 先托盘控制；必要时自写原生插件；不阻塞 MVP |
| 两套播放栈（音频/视频） | 中/低 | `AudioEngine` / `VideoEngine` 分离；UI 不耦合 |
| 许可证 | 中/高 | 同 v0.1：libmpv/FFmpeg 用 LGPL 构建或开源；分发前审查 |

---

## 12. 与 v0.1 的衔接

### 直接复用

- `MediaSource` / `StreamInfo` / `ResolverCache`；
- OpenList 适配器、鉴权、URL 刷新、错误重试；
- 设计系统、导航 shell、设置、安全存储；
- 四端构建/CI/打包；
- 目录浏览/面包屑（曲库之外的“文件浏览”入口）。

### 需要新增

- 曲库索引（SQLite）、元数据/封面/歌词；
- 音频队列、播放状态、后台会话；
- 音乐专属 UI（Now Playing、歌词、专辑/艺术家）。

### 视频阶段怎么接

- 保留 `MediaItem.mediaType`，新增 `VideoPlaybackController`；
- 视频引擎用 media_kit（libmpv），与 just_audio 并存但互不影响；
- 复用 OpenList 源、ResolverCache、设计系统、设置；
- 加入字幕/音轨/PiP/手势；
- 最后再做百度/联通直连。

---

## 13. M0 清单

```
[ ] Flutter 四端 shell + 设计 token
[ ] OpenList source：login / list / raw_url
[ ] just_audio：四端播放 MP3/FLAC
[x] Android audio_service 通知（模拟器）；锁屏待真机
[ ] macOS Now Playing / Linux MPRIS / Windows SMTC（可降级）
[ ] Range 元数据解析 + 封面 + LRC
[ ] 1,000 首扫描 + SQLite 索引
[ ] 测启动/起播/内存/包体
[ ] 决定 AudioEngine：just_audio vs media_kit
[ ] 冻结音乐 MVP 范围
```

---

## 14. 调研依据

- just_audio：https://pub.dev/packages/just_audio
- just_audio_media_kit：https://pub.dev/packages/just_audio_media_kit
- audio_service：https://pub.dev/packages/audio_service
- audio_service_mpris：https://pub.dev/packages/audio_service_mpris
- smtc_windows：https://pub.dev/packages/smtc_windows
- audio_metadata_reader：https://pub.dev/packages/audio_metadata_reader
- audiotags（备选，Rust/lofty）：https://pub.dev/packages/audiotags

> 包版本、平台行为与维护状态以 M0 实际拉取为准；本方案中的“待验证”项不要当成既定事实。
