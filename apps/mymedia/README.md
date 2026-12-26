# MyMedia · 个人跨端媒体播放器

音乐优先的跨端个人媒体播放器。支持 **WebDAV**、**SMB / CIFS** 与**本地目录**三类媒体源，统一索引到曲库和视频库；OpenList / Alist 可通过其标准 WebDAV 入口（通常是 `/dav`）接入。

- Flutter 3.50 / Dart 3.14
- 四端工程：Android / macOS / Windows / Linux
- 播放：音乐用 just_audio（Windows / Linux 走 `just_audio_media_kit`，底层 libmpv）；视频用 media_kit（libmpv）
- 曲库：drift / SQLite
- 媒体源：WebDAV（PROPFIND / Basic 认证）、SMB2/3（`dart_smb2` + 本地 HTTP Range 桥接）、本地目录（`file://`）
- 视频字幕：libmpv / libass 直接渲染到画面（保留 ASS/SSA 样式与内嵌字体；Android 内置 Noto Sans SC 兜底字体）；PGS / SUP 蓝光字幕依赖 third_party 的 libmpv 构建（见 `third_party/README.md`）
- Android 硬件解码：仅 8-bit 编码（h264 / mpeg4 / mpeg2video / vp8）走 MediaCodec；HEVC / VP9 / AV1 走软件解码（v0.2.2 起，原因见「视频 P0 验证」的当前实现说明）
- 源管理：按「网络存储 / 本地存储 / 内置」分组；添加/编辑在手机为底部表单抽屉，桌面为右侧抽屉；扫描进度同样使用自适应面板
- UI：深色影院风 + 浅色主题、响应式、Now Playing / 队列 / LRC 歌词，主要按钮统一使用 FlClash 式弹簧按压

## 当前验证状态

| 项 | 状态 |
|---|---|
| `flutter analyze` | 0 issues |
| `flutter test` | 131 个测试通过（2026-12-26 运行） |
| macOS Keychain 集成测试 | 通过（legacy keychain，无 provisioning 依赖） |
| macOS debug 构建 | 通过 |
| macOS 启动 | 通过（Impeller / Metal） |
| macOS 媒体控制 | 已接入 audio_service Now Playing 与遥控命令（按钮待人工确认） |
| WebDAV / 本地源 | 本地 mock 覆盖 PROPFIND、重定向、错误映射、Range 桥接、本地目录与路径安全 |
| 真实 WebDAV / SMB / 本地源 | 本地源与 mock 已测；WebDAV（Alist）已在 Android 17 真机走通（2026-12-26）；SMB 与其他 NAS 实例待联调 |
| Android debug 构建 | 通过（debug APK 约 246MB，全 ABI，含 full-flavor libmpv，不代表 release 包体） |
| Android release split | 通过；v0.2.2 实测 arm64 45.6MB / armeabi-v7a 41.8MB / x86_64 51.1MB（v0.2.0 为 23.1 / 20.9 / 24.3MB，换 full-flavor libmpv 后增大） |
| Android 模拟器 | 通过（Pixel 9 / API 36 / arm64，HVF 加速） |
| Android 后台通知 | 通过（真机 Android 17：上一首 / 播放暂停 / 下一首） |
| Android 锁屏 / 耳机键 / 蓝牙 | 待真机验证 |
| Windows / Linux 构建 | 需在对应系统验证 |
| 视频 P0 · macOS 构建/启动 | 通过（media_kit 已初始化） |
| 视频 P0 · macOS 演示视频 | 通过（本地 H.264 + AAC，画面正常） |
| 视频 P0 · Android release split | 通过（v0.2.0 为 arm64 37.4MB / v7a 34.6MB / x86_64 42.2MB；v0.2.2 体积同上表） |
| 视频 P0 · 真实远程源播放 | WebDAV（Alist）在 Xiaomi 2509FPN0BC / Android 17 真机播放通过（2026-12-26）；SMB 待联调 |
| 视频 P1 · 视频库（电影 / 剧集） | Widget test 通过；待人工走查 |
| 视频 P1 · 扫描 / 续播 / 继续观看 | 续播 / 继续观看已在 Android 17 真机走查通过（2026-12-26）；扫描待真机走查 |
| 视频 P1 · TMDB 刮削 | API / 服务单测通过；待真实 Key 走查 |
| Android 10-bit HEVC 硬解花屏 | 已修复并真机验证（v0.2.2）：修复前画面发绿，现 HEVC 走软件解码画面正常，H.264 仍走 MediaCodec 硬解 |
| libass 字幕渲染 | 已接入（v0.2.1）；真机确认 10-bit HEVC 影片内嵌中英 ASS 字幕正常显示 |

> 播放路径已接通，但演示曲目尚未做自动化点击验证；打开 App 点首页播放即可人工确认。

## 已实现

- 四端 Flutter 工程与响应式 shell（NavigationRail / NavigationBar）
- 领域层：`MediaSource`、`StreamInfo`、`Track`、`AudioEngine`、`Lyrics`
- 媒体源适配层：`SourceAdapter` 注册表 + WebDAV / SMB / 本地目录适配器；凭据存钥匙串，源专属选项存 `config_json`
- 演示源：6 首内置曲目 + 10 秒生成 WAV + 内置 LRC，无需账号即可看 UI/播放器
- 曲库：扫描、增量 upsert、曲目/专辑/艺术家三个 Tab（曲目置首）、搜索、收藏
- 曲目页提供「播放全部」（跟随当前搜索和艺术家筛选）；移动端把它放在 Tab 行右侧，列表底部以浮动导航为基准留出间距，不再贴底
- 曲库标题右侧不再显示纯数字 tag，改为带队列图标的「播放列表」弹簧按钮；点击后与首页共用队列抽屉
- 播放：播放/暂停、上一首/下一首、seek、随机、循环、队列
- 元数据：`audio_metadata_reader` + HTTP Range 读取前 8MB；封面落盘；首次播放时后台自动读取，不再提供手动「解析元数据」入口
- 歌词：同目录 LRC 匹配、时间轴滚动、当前行高亮
- Now Playing：沉浸式全屏播放页。移动端参考 Spotify：左上角向下收起，中间显示播放来源与艺术家，大幅封面下是当前歌词行，歌名右侧收藏，底部是放大的随机 / 上一首 / 弹簧播放 / 下一首 / 循环控制；队列、歌词和歌曲信息收进右上角更多菜单，复用 FlClash 式容器过渡。桌面端参考网易云播放页：左侧大封面，右侧顶部是标题 / 专辑 / 歌手与收藏，下方是居中的滚动歌词，底部是贯穿内容区的进度条与控制栏；播放列表和歌曲信息直接作为右上角一级按钮，不再进二级菜单。
- 移动端收起播放页使用整页下滑过渡且不启用共享封面 Hero，避免页面仍可见时封面槽先变空造成闪烁；桌面端保留共享封面飞行和淡入淡出
- Now Playing 的背景由封面派生色铺满整页并随曲目切换平滑过渡；当前歌词行与歌词列表都有克制的淡入和字号过渡
- 主题：深色 / 浅色 / 跟随系统；设置页包含外观（主题、液态玻璃）、视频（TMDB 刮削）、关于（版本、GitHub 仓库、检查更新）
- 视觉：参考 FlClash 的中性卡片布局、左侧栏 / 底部导航、Pill Tabs
- 液态玻璃是全局外观设置（无 / 标准 / 极致，默认标准）：导航栏、迷你播放器、顶栏按钮、更多菜单、底部表单和对话框一起切换；页面内容延伸到导航与播放器下方，玻璃能模糊到真实内容。内容卡片保持实色，保证封面与文字可读性和滚动性能
- 交互：全局无 Ink 水波纹；Tab 切换即时无重叠；Now Playing / 专辑详情有克制场景动画；侧栏使用 FlClash 式弹性滑动指示器；曲库 Tab 胶囊滑动
- 移动端底部导航为悬浮胶囊：按压整体放大，选中透镜按弹簧移动，拖动时跟随手指并按速度拉伸、刹车压缩，越界走橡皮筋，松手按 100ms 速度投影提交；跨项有触感反馈
- 迷你播放器为带圆角、左右留白和阴影的浮动条，与底部导航保持间距；播放进度贴在卡片顶部
- 曲目右侧更多菜单复用同一套液态玻璃菜单，提供「立即播放 / 下一首播放 / 加入队列」，靠近屏幕底部时自动向上展开
- 媒体源按「网络存储 / 本地存储 / 内置」分组；卡片展示类型标签、来源位置、上次连接时间与索引数量；「添加媒体源」为弹簧按钮
- 更多菜单按 prism_ui 的 platter 时序从按钮本体展开：小液滴在弹簧中长大，圆角先撑成胶囊再收成菜单，带 FlClash 的 dip 起伏和内容模糊；按钮图标随液滴收缩淡出，最终卡片覆盖按钮原位置。展开时按钮液滴与卡片通过 goo 颈部融合；玻璃开启时卡片为 BackdropFilter 磨砂 + 半透明染色 + 高光描边，关闭时为实色。按压整体放大；手指拖出卡片边缘才以橡皮筋跟随并回弹；按住可在菜单行之间滑动选择；媒体源卡片复用该组件；点击菜单外空白会在 pointer down 时立即开始收起动画，不再等 tap 确认，但保留收起过渡
- 曲库 Tab 行固定高度，切换「曲目 / 专辑 / 艺术家」时右侧「播放全部」显隐不会让胶囊上下抖动
- 首页标题栏固定为页面同色（参考 FlClash PrismScaffold，主体在标题栏下方滚动，不再有半透明色带），标题位置与其他页面一致；右上角改为播放列表按钮
- 播放列表在移动端从底部弹出，桌面端从右侧滑出抽屉；首页顶部播放列表按钮、曲库标题右侧的播放列表按钮和 Now Playing 主播放键都使用 FlClash `ElasticPress` 的弹簧按压（`min(1/4, 16 / 最长边)`，press spring 311 / 0.593）
- 卡片/菜单/导航栏移除明显描边，改用表面色与阴影区分层级
- 动效参数与交互节奏参考 FlClash 的 prism_ui（GPL-3.0），按行为在本项目内重写，未引入其代码依赖；玻璃使用 Flutter `BackdropFilter` 与自绘 goo 路径近似，不是其自定义 shader
- 自定义右侧边缘滚动条，顶部从标题栏下方开始，滚动到顶时停在顶部；页面标题统一为 24px 且不再带副标题
- 详情页返回按钮避开 macOS 红绿灯；添加/编辑媒体源在移动端为底部表单抽屉（点空白不关闭），桌面端为右侧滑出抽屉；扫描进度同样使用自适应面板；主要按钮、播放器控制与播放页按钮统一使用 FlClash 式弹簧按压
- Android 启动时请求通知权限；macOS 使用 legacy Keychain，不依赖 provisioning profile 或 Keychain Sharing entitlement
- Android release 通过 `res/raw/keep.xml` 保留 audio_service 的播放控制图标，避免资源裁剪后通知栏无法创建
- macOS 标题栏已融入内容区，顶部不再保留独立空白栏

## 运行

```bash
cd apps/mymedia
flutter pub get
dart run build_runner build
flutter run -d macos
```

macOS 本机 Flutter 装在 `~/development/flutter`（Windows 开发机在 `D:\flutter`）；如果 `flutter` 不在 PATH：

```bash
export PATH="$HOME/development/flutter/bin:$PATH"
```

Windows 上如果项目在 D 盘而 pub 缓存在 C 盘，Kotlin 增量编译可能报 `Could not close incremental caches ... different roots`；把 `PUB_CACHE` 指到与项目同盘的目录（例如 `PUB_CACHE=D:/pub-cache`）后重新 `flutter pub get` 再构建即可。

macOS 如果 `xcode-select` 指向 CommandLineTools：

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
flutter build macos --debug
```

其他平台：

```bash
flutter run -d windows
flutter run -d linux
flutter run -d <android-device-id>
```

### Android 模拟器

本机是 Apple Silicon 时用 arm64 镜像，第一次需要下载约 1.5GB：

```bash
export ANDROID_HOME="$HOME/Library/Android/sdk"
yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" "system-images;android-36;google_apis;arm64-v8a"
echo no | "$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" create avd -n MyMedia_Pixel9 -k "system-images;android-36;google_apis;arm64-v8a" -d pixel_9
```

启动模拟器并安装 release 包（AVD 已创建时只需第一条）：

```bash
"$ANDROID_HOME/emulator/emulator" -avd MyMedia_Pixel9 -gpu host -memory 4096 -cores 4
"$ANDROID_HOME/platform-tools/adb" install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

Windows 开发机上 Android SDK 位于 `%LOCALAPPDATA%\Android\sdk`（见本地 `android/local.properties` 的 `sdk.dir`），上述脚本里的 `$ANDROID_HOME/...` 换成 `$LOCALAPPDATA/Android/sdk/...` 即可。

## 演示媒体

内置一个「演示媒体」源，同时包含 3 张演示专辑（6 首）和一个示例视频，无需账号或网络。

音频：

1. 打开 App，首页点“从这里开始”的播放按钮；
2. 底部出现迷你播放器；
3. 点迷你播放器进入 Now Playing；
4. 点“歌词”查看内置 LRC，点“队列”看播放列表。

视频：

1. 打开底部「视频」Tab；
2. 「电影」分类里点「Sintel」播放；
3. 播放后首页会出现「继续观看」。

演示音频是生成的正弦和弦 WAV；演示视频是随包内置的 12 秒 Sintel 预告片片段（854×480，H.264 + AAC，约 820KB）。来源与许可见 [assets/videos/ATTRIBUTION.md](assets/videos/ATTRIBUTION.md)。

## 接入媒体源

进入「媒体源」→「添加媒体源」，选择类型：

- **WebDAV**：填协议（http / https）、IP 或域名、端口（留空则 http 80 / https 443）、路径前缀（Alist / OpenList 通常填 `/dav`，Nextcloud 等通常为 `/remote.php/dav/files/<用户名>`）、用户名与密码；自签名 HTTPS 可打开「忽略证书错误」。保存前会执行一次 PROPFIND 深度 1 验证。
- **SMB / CIFS**：填主机地址、共享名（可点「列出共享」从服务器读取）、用户名（留空为访客/匿名）、密码、可选域；保存前会验证共享和凭据。播放时由应用内回环 HTTP 服务把 SMB 文件按 Range 转发给播放器，seek 与流式播放和普通 HTTP 一致。
- **本地目录**：填本机路径，或点「浏览」选择目录（macOS 已加入 user-selected 只读沙盒权限）。Android 上通过共享存储读取媒体文件，首次保存会请求音频/视频读取权限。

每种类型都可以分别设置「音乐根目录」和「视频根目录」（本地源下是相对所选目录的子目录，留空或 `/` 表示整个目录）。

说明：

- 密码等凭据保存在系统钥匙串（`SecureTokenStore`），只写入 `sources` 表的非敏感字段；不同源的专属选项（SMB 共享名/域、WebDAV 忽略证书）以 JSON 存在 `config_json`。
- 从旧版本升级时，数据库 v5 迁移会移除旧的 OpenList 源及其索引（OpenList 登录 token 不能当 WebDAV 密码复用），重新按 WebDAV 添加即可；旧 OpenList import 路径保留为 deprecated shim。
- WebDAV 直链会把 Basic 认证头交给播放器（just_audio / libmpv 均支持）；自建服务常用 HTTP，Android/macOS 已允许明文 HTTP，正式环境建议 HTTPS。
- SMB 使用 `dart_smb2`，其构建钩子会在首次构建时下载并校验 libsmb2 原生库（需网络）；也可在 `hooks.user_defines.dart_smb2.libsmb2` 指向本地副本。
- 「扫描全部」依次扫描音频、视频，并按需调用 TMDB 刮削；单项扫描在卡片「更多」菜单里。

## 视频 P1（当前）

- 新增「视频」tab：**文件夹无关的视频库**，按「电影 / 剧集」分类展示；
- 媒体源可以分别设置「音乐根目录」和「视频根目录」；主操作是「扫描全部」，单项「扫描音频 / 扫描视频」收在卡片「更多」菜单里；
- 扫描递归遍历视频根目录，按文件名和目录名分类：
  - 电影：`Inception.2010.1080p...` → 片名 + 年份；
  - 剧集：`S02E03` / `1x04` / `第5集` / `Season 03/05 - ...` → 剧名 + 季 + 集；
- 电影直接播放；剧集先进入剧集页，再按季选集播放；
- 播放中每 5 秒写入视频进度，暂停、退出和 seek 也会写；
- 首页出现「继续观看」，点卡片从上次位置续播，播放页也可以「从头播放」；
- 403 / 播放错误会自动失效 `ResolverCache`，从当前位置重新解析一次（30 秒内最多一次）；
- 复用 P0 播放器的音轨 / 字幕轨 / 倍速 / seek；诊断面板默认关闭；
- 播放页提供视频信息面板（元数据、流与性能、音视频 / 字幕参数）、播放列表、手势（横滑 seek、左侧竖滑亮度、右侧竖滑音量）、锁定，以及播完 5 秒倒计时自动切下一集；
- 全屏在桌面走 `window_manager`，移动端为沉浸式 + 横屏；桌面键盘：空格播放 / 暂停、`←` / `→` ±10 秒、`↑` / `↓` 音量、`F` 全屏、`M` 静音、`Esc` 退出全屏。

### TMDB 刮削

- 设置 → 视频 → TMDB 刮削，填入 v3 API Key 或 v4 Read Access Token；
- Token 只保存在系统钥匙串，不写入 SQLite；
- 扫描全部 / 扫描视频时，先建立本地索引，再对未刮削的电影 / 剧集调用 TMDB：
  - 电影逐条匹配；
  - 剧集按剧名匹配一次，把剧名、年份、简介、海报写到所有剧集；
- 标题、简介使用 `zh-CN`；海报下载到本地 `video_posters` 缓存，列表离线也能显示；
- 匹配失败的条目保留本地标题，下次扫描会重试；
- 未配置 Token 时只做本地文件名分类，扫描完成后提示去设置。

「演示媒体」会同时提供 6 首演示音频和「Sintel」视频，视频库里直接可见。

仍待：手动「重新刮削」入口、季/集级标题、NFO 支持、外挂字幕（含编码识别）、PiP、缩略图。

## 视频 P0 验证

P0 技术验证通路仍然保留，用来确认 media_kit（libmpv）能否作为四端视频内核。

入口：媒体源页 → 卡片「更多」→「浏览原始目录（P0）」。演示媒体不再单独暴露原始目录。

流程：

1. 输入媒体源目录（例如 `/Movies`），点「打开」；
2. 点任意视频文件；
3. 播放页右上角显示 P0 诊断：源 host、是否注入鉴权头、解析耗时、首帧耗时、分辨率、像素格式、音轨 / 字幕轨；
4. 底部可播放 / 暂停、±10 秒、拖动 seek、切换倍速、音轨和字幕轨。

先用内置「Sintel」确认本机解码和画面输出，再用真实 WebDAV / SMB / 本地样本逐项验证：

- 1080p H.264 MP4（基础）；
- 4K HEVC 10bit MKV（硬解/软解）；
- 多音轨 + 内嵌 ASS 字幕；
- 20GB 以上 remux（seek 和弱网缓冲）；
- WebDAV 带 Basic 认证头的直链与 SMB 回环桥接（鉴权、Range seek）。

当前实现说明：

- 视频引擎是 `MediaKitVideoEngine`，UI 只依赖 `VideoEngine` 接口；
- 演示视频通过 `DemoSource` 的视频分支走完整的 `list → resolve → StreamInfo` 路径，和其他媒体源行为一致；
- 进入视频时会暂停音乐，并切换到 movie 音频会话；
- 字幕由 libmpv / libass 直接在视频表面渲染（v0.2.1 起），保留 ASS/SSA 样式、定位与内嵌字体；Android 内置 Noto Sans SC 作为兜底字体；PGS / SUP 蓝光字幕依赖 `third_party` 中的 full-flavor libmpv；
- 诊断面板提供「用软件解码重开」（`hwdec=no`，只对当前播放会话生效、不持久化），用于对比硬解 / 软解；
- Android 上 MediaCodec 硬解只用于 h264 / mpeg4 / mpeg2video / vp8，HEVC / VP9 / AV1 走软件解码（v0.2.2 起）。原因：media_kit 的 Android 默认 `hwdec=auto-safe` 在 `vo=gpu` 下会落到 mpv 的 `mediacodec-copy`（MediaCodec ByteBuffer 回读），该路径只支持 8-bit NV12 输出；高通解码器对 10-bit HEVC/VP9/AV1 返回 10-bit（TP10）缓冲，mpv 按 8-bit 读取会花屏发绿。实现见 `lib/playback/media_kit_video_engine.dart` 的 `_androidHwdecCodecs`；
- P1 已加入进度表、续播和继续观看；外挂字幕、PiP 仍是后续；
- Android 包体：v0.2.0 音乐版 arm64 23.1MB；加入视频 P0 后 37.4MB；v0.2.2 换 full-flavor libmpv 后 arm64 45.6MB（另含 0.8MB 演示视频）。

## 目录结构

```
lib/
  app/        app、router、shell、providers
  core/       文件名 / 视频名解析、格式化、ID
  domain/     纯 Dart 模型与接口
  data/       sources/（WebDAV、SMB、本地目录适配器）、demo、drift DB、metadata、lyrics、TMDB、更新服务
  playback/   JustAudioEngine、MediaKitVideoEngine（libmpv 视频）、media session
  features/   home / library / player / sources / settings / video
  ui/         设计 token、主题、通用组件
```

边界规则：

- `domain/` 不依赖 Flutter 和具体网盘；
- `data/` 不依赖 UI；
- `playback/` 只依赖 domain + Flutter；
- UI 不直接调用 just_audio / dio / drift，统一走 controller 与 service。

## M0 清单

- [x] 四端 Flutter 工程
- [x] 领域接口与分层
- [x] WebDAV（PROPFIND / Basic / 重定向）、SMB（dart_smb2 + HTTP Range 桥接）、本地目录源
- [x] 本地 mock 网络测试
- [x] drift 曲库 + 演示数据 + 扫描
- [x] just_audio 播放 + 队列 / 随机 / 循环
- [x] Now Playing / 迷你播放器 / 队列 / 歌词
- [x] 元数据 Range 解析（MP3/FLAC/OGG/Opus；M4A 尽力）
- [x] 深浅色主题 + 响应式布局
- [x] 无 Ink 水波纹；Tab 切页即时；播放器 / 详情场景动画
- [x] analyze / test / macOS 构建与启动
- [x] Android debug + release split 构建
- [ ] 真实 WebDAV / SMB 设备联调
- [x] Android 通知权限运行时请求
- [x] Android 17 真机验证通知栏三键与后台播放
- [ ] Android 真机锁屏 / 耳机键 / 蓝牙测试
- [ ] Windows / Linux MPRIS / SMTC
- [x] 视频 P0 通路（media_kit + 媒体源目录浏览 + 诊断播放页）
- [x] 视频 P0 演示视频（macOS 本地 H.264 + AAC 播放正常）
- [ ] 视频 P0 真实样本验证（4K HEVC / ASS / 多音轨 / seek）
- [x] 视频 P1 基础（视频库、电影 / 剧集分类、扫描、续播 / 继续观看、视频根目录）
- [x] 视频 P1 · TMDB 刮削（标题、年份、简介、海报；本地缓存）
- [x] 视频字幕 libmpv / libass 渲染（含 PGS / SUP，v0.2.1）
- [x] Android 10-bit HEVC 硬解花屏修复（v0.2.2，真机验证）
- [ ] 视频 P1 增强（手动重刮、季/集标题、NFO、外挂字幕、PiP）

## 已知限制

- 视频已有文件夹无关的 P1 基础与 TMDB 刮削；NFO、季/集级标题、外挂字幕、PiP、HDR、离线缓存尚未开始。
- 液态玻璃是 `BackdropFilter` + 自绘路径近似，低端机建议设为「无」或「标准」；内容卡片保持实色，避免滚动时大面积模糊。
- 未做离线缓存 / 下载；播放依赖网络。
- 扫描只做 upsert/更新，不自动删除源里已经消失的文件；移除媒体源会删除该源的本地索引。
- Windows / Linux 系统媒体键与 MPRIS/SMTC 未接；App 需保持运行。
- Linux 端不打包 libmpv（`media_kit_libs_linux` 只做初始化），运行时从系统加载 `libmpv.so` / `libmpv.so.2`，需要用户自行安装；macOS / Windows / Android 已随包内置。详见 `third_party/README.md` 与 `docs/发布与自动更新.md`。
- Android 通知栏的上一首 / 播放暂停 / 下一首已在 Android 17 真机验证；macOS 通过 audio_service 接入 Now Playing，遥控按钮待人工确认；锁屏、耳机键、蓝牙和真机省电策略仍待验证。
- M4A 的 moov 在文件尾部时，远程标签解析可能失败，会回退文件名。
- LRC 目前按 UTF-8 读取，GBK 歌词可能乱码。
- 播放列表表已建，UI 未做。
- 本地目录源在 Android 上需手动输入可访问的路径（系统 SAF 的 `content://` 目录尚不支持）；iOS 目录选择与书签持久化未做。
- WebDAV 已用 Alist 实例在 Android 17 真机验证播放与续播（2026-12-26）；SMB 与其他 WebDAV 服务端（Nextcloud、群晖等）仍需真机联调。
- Android 上 HEVC / VP9 / AV1 一律软件解码（见「视频 P0 验证」）；10-bit HEVC 1080p 实测可正常播放，4K / 高码率 HEVC 10-bit 的软解流畅度待确认。
- 诊断面板的「用软件解码重开」只对当前播放会话生效，不持久化。
- `sqlite3_flutter_libs` 经 drift_flutter 传递依赖，已被标记 EOL；drift 使用 sqlite3 native assets。

## 下一步

1. 拿真实 SMB 与其他 WebDAV 服务端（Nextcloud、群晖等）联调：验证 → 扫描 → 播放 → seek → 歌词；WebDAV（Alist）已走通，见「已知限制」；
2. Android 真机：锁屏、耳机键、蓝牙、厂商省电策略；
3. 决定是否在 M1 把桌面媒体会话换成 audio_service + MPRIS/SMTC；
4. 进入 M1：播放列表、批量元数据、封面缓存、错误态与弱网优化。
