# MyMedia

个人跨端媒体播放器：音乐优先，先接 OpenList，后续再做视频播放与更多网盘。

## 下载

从 [GitHub Releases](https://github.com/ALosee/MyMedia/releases) 下载各平台安装包：

- Android：`MyMedia-<version>-android-universal.apk`
- macOS（Apple Silicon）：`MyMedia-<version>-macos.dmg`
- Windows x64：`MyMedia-<version>-windows-setup.exe`
- Linux x64：`MyMedia-<version>-linux-x86_64.tar.gz`

安装后可在 **设置 → 关于 → 检查更新** 中检查、下载并打开新版本安装包。

## 文档

- [长期技术方案 v0.1](docs/MyMedia-技术方案-v0.1.md)
- [音乐优先 MVP 执行方案 v0.2](docs/MyMedia-音乐优先-MVP-v0.2.md)
- [发布与自动更新](docs/发布与自动更新.md)

## M0 代码

M0 骨架在 [apps/mymedia](apps/mymedia)，包含：

- Android / macOS / Windows / Linux 四端 Flutter 工程
- OpenList 源：登录、列目录、raw_url、扫描曲库
- just_audio 播放 + 队列 / 循环 / 随机
- drift / SQLite 曲库、演示数据、收藏
- Now Playing、迷你播放器、LRC 歌词、媒体源管理、设置
- 深色影院风 + 浅色主题 + 响应式布局

运行方式、已验证项和限制见 [apps/mymedia/README.md](apps/mymedia/README.md)。

## 快速开始

```bash
cd apps/mymedia
flutter pub get
dart run build_runner build
flutter run -d macos
```

本机 Flutter 位于 `~/development/flutter`。
