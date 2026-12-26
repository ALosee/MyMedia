# MyMedia

个人跨端媒体播放器：音乐 + 视频。支持 **WebDAV**、**SMB / CIFS** 与**本地目录**三类媒体源，统一索引到曲库和视频库；OpenList / Alist 可通过其标准 WebDAV 入口（通常是 `/dav`）接入。

## 下载

从 [GitHub Releases](https://github.com/ALosee/MyMedia/releases) 下载各平台安装包（文件名带版本号，例如 `MyMedia-0.2.2-android-arm64.apk`）：

- Android：`MyMedia-<版本>-android-arm64.apk`（绝大多数手机）、`MyMedia-<版本>-android-armv7.apk`（旧 32 位设备）、`MyMedia-<版本>-android-x86_64.apk`（模拟器）
- macOS：`MyMedia-<版本>-macos-universal.dmg`（Intel / Apple Silicon）
- Windows x64：`MyMedia-<版本>-windows-x64-setup.exe`
- Linux x64：`MyMedia-<版本>-linux-x86_64.tar.gz`

Android 按 CPU 架构分包，不提供 universal APK；不确定时选 `arm64`。应用内更新会自动选择与当前设备匹配的安装包。

Linux 包不内置 libmpv，解压后需要系统已装 `libmpv`（例如 `sudo apt install libmpv2` 或 `mpv`）；macOS / Windows / Android 已随包内置。iOS 暂未提供安装包。

安装后可在 **设置 → 关于 → 检查更新** 中检查、下载并打开新版本安装包。

## 文档

- [长期技术方案 v0.1](docs/MyMedia-技术方案-v0.1.md)（规划文档，实施现状见文首说明）
- [音乐优先 MVP 执行方案 v0.2](docs/MyMedia-音乐优先-MVP-v0.2.md)（规划文档，实施现状见文首说明）
- [发布与自动更新](docs/发布与自动更新.md)
- 各版本发布说明见 [docs/releases](docs/releases)
- 应用功能、验证状态与已知限制见 [apps/mymedia/README.md](apps/mymedia/README.md)

## 当前功能概览

- Android / macOS / Windows / Linux 四端 Flutter 工程
- 媒体源：WebDAV、SMB / CIFS、本地目录，以及内置演示源；OpenList / Alist 通过其标准 WebDAV 入口接入
- 音乐：just_audio 播放（Windows / Linux 走 media_kit）、drift / SQLite 曲库、队列 / 循环 / 随机、Now Playing、LRC 歌词、收藏、元数据与封面
- 视频：media_kit（libmpv）播放内核；文件夹无关的视频库（电影 / 剧集）、续播与继续观看、TMDB 刮削、libmpv / libass 字幕（含 PGS / SUP 蓝光字幕）
- 应用内检查更新（GitHub Releases）

## 快速开始

```bash
cd apps/mymedia
flutter pub get
dart run build_runner build
flutter run -d macos
```

需要 Flutter 3.50+ / Dart 3.14+，`flutter` 需在 PATH 中（本机 Windows 开发环境位于 `D:\flutter`，macOS 在 `~/development/flutter`）。
