# Catalina video color compatibility

This opt-in Windows workaround addresses the attachment failure reported in
[issue #3545](https://github.com/BlueBubblesApp/bluebubbles-app/issues/3545).
The original MP4 arrived intact on the Mac, but Catalina's native media export
failed. A stream-copy metadata correction allowed native export and actual
iMessage delivery to complete without re-encoding the video or audio.

Enable **Desktop Settings → Video Compatibility → Catalina Video Color
Compatibility** only for affected video uploads. The preference defaults to off,
and preparation runs only for Windows clients connected to macOS 10.15 servers.

Install `ffmpeg.exe` and `ffprobe.exe` on Windows PATH, or place both in
`video-tools/` beside the application executable. No executables are downloaded
or added to the application bundle by this change. If either tool is absent,
the opted-in upload stops with an actionable dependency error. Turning the
preference off retains the normal upload path. Executables are never downloaded
automatically. The tested tools are Gyan FFmpeg/FFprobe 9.0.2; an FFmpeg build
with the `h264_metadata` bitstream filter is required.

The preparation checks MP4, M4V and MOV files for the observed combination:

```text
codec_name=h264
color_primaries=bt709
color_transfer=bt709
color_space=smpte170m
```

Only that combination is normalized to consistent BT.709 descriptions in the
H.264 stream and container. The operation uses `-map 0 -c copy` and the
`h264_metadata` bitstream filter, preserving encoded media and source files.
It probes the output before uploading and removes its unique temporary directory
after completion or failure. The prepared file's size is used for chunking.
Photos, GIFs, audio, other codecs and other color descriptions pass unchanged.

Mixed color descriptions are not inherently invalid: a synthetic clip with the
same combination exported successfully on the affected Catalina VM. This is
therefore a targeted, opt-in compatibility workaround, not a universal diagnosis
or a claim that all such videos need correction. It does not address SMS/MMS size
limits, connectivity failures or unrelated attachment errors.

## Validation

- Pure helper tests cover matching, source preservation, untouched formats,
  timeout/failure cleanup, output verification, concurrency, missing tools and
  discovery precedence (packaged tools, then quoted Windows PATH entries).
- Settings tests check default-off and serialization behavior. Widget tests cover
  the Material, iOS and Samsung settings skins at narrow and wide sizes.
- The opt-in Windows integration test runs real FFmpeg/FFprobe through the real
  send actions and Dio multipart serialization for single, chunked and
  multi-attachment uploads. A local adapter captures requests without sending
  messages or opening a network connection. It verifies the received metadata,
  filename, chunk order, staged multipart reference and unchanged source bytes.
  Run it with `BB_VIDEO_TEST_INPUT` pointing to an affected local H.264 MP4:
  `flutter test test/services/video_upload_compat_http_test.dart`.
  This test skips when the environment variable is absent or the OS is not Windows.
- The original private clip passed full-length native Catalina export after the
  metadata correction. The reporter confirmed successful delivery through the
  working Windows prototype. That prototype is separate from this upstream
  implementation; these checks do not replace end-to-end release testing.

The external media tools are an explicit optional dependency. This change does
not add a Dart package, redistribute executables or download them automatically.
Linux and Android retain their existing upload behavior; upstream platform build
checks still require a maintainer's approval for this fork's workflow.
No Messages database, iMessage registration, Apple account, VM identity or macOS
settings are changed.
