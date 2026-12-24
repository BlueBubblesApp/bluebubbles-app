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
the existing upload path is retained and the compatibility skip is logged.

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

- `flutter test test/services/video_upload_compat_test.dart` covers source
  preservation, targeted matching, untouched formats, partial-output cleanup,
  output verification and concurrent temporary files. These tests inject a
  runner and do not need FFmpeg or private attachments.
- `flutter test test/services/video_upload_compat_settings_test.dart` checks
  default-off and serialization behavior.
- The original private clip passed full-length native Catalina export after the
  metadata correction. The reporter confirmed successful delivery through the
  working Windows prototype. The upstream opt-in/chunked integration is separate
  from that installed prototype and still needs target-platform review.

Whether to use the project's existing native media tooling or move preparation
to the server remains a maintainer design decision. No Messages database,
iMessage registration, Apple account, VM identity or macOS settings are changed.
