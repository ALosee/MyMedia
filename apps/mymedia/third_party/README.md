# Vendored media_kit Apple libmpv packages

`media_kit_libs_macos_video` and `media_kit_libs_ios_video` here are the
published 1.1.4 packages (MIT, from pub.dev, `media-kit/media-kit`), wired in
through `dependency_overrides` in `../../pubspec.yaml`.

Reason: 1.1.4 pins `media-kit/libmpv-darwin-build` **v0.6.0**, whose FFmpeg is
built without the `pgssub` decoder, so PGS/SUP (Blu-ray) subtitles fail with
`Could not find subtitle decoder for format 'hdmv_pgs_subtitle'`. Upstream
`main` (commit `16ea556`, 2026-11-23) already bumps both packages to **v0.7.3**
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

Drop the `dependency_overrides` and this directory once a `media_kit_libs_*`
release with libmpv-darwin-build v0.7.x (or newer) is on pub.dev.
