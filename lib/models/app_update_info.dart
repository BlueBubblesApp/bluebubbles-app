import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:github/github.dart' hide Source;

class AppUpdateInfo {
  final bool available;

  /// Null only when no matching release was found at all (e.g. none is as new
  /// as the installed version) — in that case [available] is always `false`
  /// too, so callers only need to null-check after confirming [available].
  final Release? latestRelease;

  final bool isDesktopRelease;

  final String version;
  final String code;
  final String buildNumber;

  /// Populated only for the Android GitHub-sideload auto-update flow, where
  /// [latestRelease] is required to carry an `.apk` asset.
  final String? apkDownloadUrl;
  final String? apkAssetName;
  final int? apkSizeBytes;

  AppUpdateInfo({
    required this.available,
    this.latestRelease,
    required this.isDesktopRelease,
    required this.version,
    required this.code,
    required this.buildNumber,
    this.apkDownloadUrl,
    this.apkAssetName,
    this.apkSizeBytes,
  });

  /// From what `SettingsService.getAppUpdateDict` returns, which can cross an isolate boundary
  factory AppUpdateInfo.fromMap(Map<String, dynamic> map) {
    final parsed = map['parsedVersion'] as Map<String, String>;
    return AppUpdateInfo(
      available: map['available'] as bool,
      latestRelease: map['latestRelease'] as Release?,
      isDesktopRelease: map['isDesktopRelease'] as bool,
      version: parsed['version']!,
      code: parsed['code']!,
      buildNumber: parsed['build']!,
      apkDownloadUrl: map['apkDownloadUrl'] as String?,
      apkAssetName: map['apkAssetName'] as String?,
      apkSizeBytes: map['apkSizeBytes'] as int?,
    );
  }

  /// " (Beta)" after [version] for a beta release, or an empty string for a stable one.
  String get channelSuffix =>
      AppUpdateChannelInfo.isBeta(latestRelease?.tagName ?? "") ? " (${AppUpdateChannel.beta.label})" : "";
}
