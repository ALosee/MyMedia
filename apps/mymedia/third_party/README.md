# Vendored media_kit libmpv packages

The `media_kit_libs_*` packages here are the published packages (MIT, from
pub.dev, `media-kit/media-kit`), wired in through `dependency_overrides` in
`../../pubspec.yaml`.

Reason: the libmpv builds those packages ship have FFmpeg compiled without the
`pgssub` decoder, so PGS/SUP (Blu-ray) subtitles fail with
`Could not find subtitle decoder for format 'hdmv_pgs_subtitle'`. The vendored
copies point at libmpv builds that include the PGS decoder.

Coverage per platform:

| Platform | How the PGS-capable libmpv is provided |
| --- | --- |
| macOS / iOS | vendored `media_kit_libs_{macos,ios}_video` (below) |
| Android | vendored `media_kit_libs_android_video` (below) |
| Windows | not vendored; `../../windows/CMakeLists.txt` swaps in the official mpv build (below) |
| Linux | not vendored; `media_kit_libs_linux` bundles no libmpv, so the system libmpv is used |

## macOS / iOS (`media_kit_libs_macos_video`, `media_kit_libs_ios_video` 1.1.4)

1.1.4 pins `media-kit/libmpv-darwin-build` **v0.6.0**. Upstream `main` (commit
`16ea556`, 2026-11-23) already bumps both packages to **v0.7.3**
("fix(ffmpeg): enable PGS subtitle decoder"), but 1.1.5 has not been published
to pub.dev yet.

Only the following files differ from the published 1.1.4 packages:

- `macos/Makefile` (macOS) and `ios/Makefile` (iOS): libmpv-darwin-build
  v0.6.0 -> v0.7.3 with the upstream v0.7.3 checksums, plus the GNU
  tar/sed portability flags, copied from media-kit `main` @ `16ea556`.
- `create_framework_symlinks.sh`: `cut -d '-' -f 1 -f 3` ->
  `cut -d '-' -f 1,3` (upstream fix `b5cc17c`; BSD cut rejects the former).
- `macos/.gitignore` / `ios/.gitignore`: ignore the downloaded
  `.cache`/`Frameworks` artifacts.

## Android (`media_kit_libs_android_video` 1.3.8)

1.3.8 downloads the `default` flavor of `media-kit/libmpv-android-video-build`
**v1.1.7**, whose FFmpeg decoder list has no `pgssub` (also missing from
v1.1.11 `default`). Only `android/build.gradle` differs from the published
1.3.8 package: it downloads the **`full` flavor of v1.1.11** for the four ABIs
instead, with the MD5 checksums of those jars. The `full` flavor enables all
FFmpeg decoders (still `--disable-gpl --disable-nonfree`, like `default`), so
`pgssub` is included. `libmediakitandroidhelper.so` is byte-identical to the
1.1.7 one. Cost: `libmpv.so` grows by about 4 MB per ABI (arm64-v8a 12.4 MB ->
16.1 MB; x86_64 13.1 MB -> 19.8 MB) in each split APK.

## Windows (not vendored)

`media_kit_libs_windows_video` 1.0.11 ships `mpv-dev-x86_64-20230924-git-652a1dd`
(2023-09-24), which has no `pgssub` decoder either. Nothing is vendored for
Windows; instead `../../windows/CMakeLists.txt` downloads the official mpv
Windows build (`shinchiro/mpv-winbuild-cmake`, tag `20261210`, commit
`afd386480c`, SHA-256 pinned) at configure time, extracts `libmpv-2.dll` and
installs it into the bundle after `PLUGIN_BUNDLED_LIBRARIES`, so it replaces
the copy the package brings along. The download is cached under
`${CMAKE_BINARY_DIR}` and reused while the archive hash matches, so the first
Windows build needs network access.

## Linux (not vendored)

`media_kit_libs_linux` 1.2.1 bundles **no** libmpv (`media_kit_libs_linux_bundled_libraries`
is empty): it links against the system libmpv, which is why
`.github/workflows/release.yml` installs `libmpv-dev mpv` from apt before
building. PGS support on Linux therefore depends on the distribution's libmpv
build; whether the runner image (`ubuntu-latest`) ships a `pgssub`-capable
libmpv — and therefore whether PGS subtitles work in the released Linux
tarball — is **待确认**. `media_kit_libs_linux` does bundle the
mimalloc object file used for static allocation override.

## When to remove

Drop the `dependency_overrides` and the corresponding directory once
`media_kit_libs_*` releases with PGS-capable libmpv builds are published on
pub.dev. The Windows download step in `../../windows/CMakeLists.txt` can be
removed at the same time, as long as the libmpv shipped by
`media_kit_libs_windows_video` includes the `pgssub` decoder.
