# Vendored media_kit libmpv packages

The `media_kit_libs_*` packages here are the published packages (MIT, from
pub.dev, `media-kit/media-kit`), wired in through `dependency_overrides` in
`../../pubspec.yaml`.

Reason: the libmpv builds those packages ship have FFmpeg compiled without the
`pgssub` decoder, so PGS/SUP (Blu-ray) subtitles fail with
`Could not find subtitle decoder for format 'hdmv_pgs_subtitle'`. The vendored
copies point at libmpv builds that include the PGS decoder.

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

## When to remove

Drop the `dependency_overrides` and the corresponding directory once
`media_kit_libs_*` releases with PGS-capable libmpv builds are published on
pub.dev.
