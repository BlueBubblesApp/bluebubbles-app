import 'media_player_adapter.dart';

/// No-op on native platforms, where widgets use `package:media_kit` directly
/// (initialized in `StartupTasks` / `desktop_init_native.dart`).
void ensureMediaPlayerInitialized() {}

/// Native targets render audio and video via `media_kit` directly rather than
/// [MediaPlayerAdapter] (which is only instantiated when `!Capabilities.hasNativeMediaKit`).
MediaPlayerAdapter createMediaPlayerAdapter() {
  throw UnsupportedError(
    'MediaPlayerAdapter is only supported on Web (native targets use media_kit directly).',
  );
}
