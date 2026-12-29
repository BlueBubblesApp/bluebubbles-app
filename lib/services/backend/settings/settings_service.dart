import 'dart:async';
import 'dart:math';

import 'package:bluebubbles/app/layouts/settings/pages/advanced/private_api_panel.dart';
import 'package:bluebubbles/app/wrappers/scrollbar_wrapper.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/interfaces/server_interface.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:get/get.dart';
import 'package:github/github.dart' hide Source;
import 'package:in_app_update/in_app_update.dart' as play;
import 'package:local_auth/local_auth.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:store_checker/store_checker.dart';
import 'package:bluebubbles/models/models.dart' show ServerDetails, AppUpdateInfo, ServerUpdateInfo;
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:version/version.dart';
import 'package:get_it/get_it.dart';

// ignore: non_constant_identifier_names
SettingsService get SettingsSvc => GetIt.I<SettingsService>();

class SettingsService {
  late Settings settings;
  FCMData fcmData = FCMData();
  bool _canAuthenticate = false;
  bool _showingPapiPopup = false;
  Completer<void> initCompleted = Completer<void>();

  /// Cached server details. Populated from [PrefsSvc] on startup and refreshed
  /// in the background via [refreshServerDetails]. Access via the [serverDetails]
  /// getter; use [_serverDetails] within this class for reactive ([Obx]) access.
  final Rx<ServerDetails> _serverDetails = const ServerDetails.empty().obs;

  bool get canAuthenticate =>
      _canAuthenticate && (Capabilities.isWindows || (FilesystemSvc.androidInfo?.version.sdkInt ?? 0) > 28);

  Future<void> init({bool headless = false}) async {
    settings = Settings.getSettings();
    // Populate server details from prefs so sync getters are usable immediately.
    _serverDetails.value = ServerDetails(
      macOSVersion: PrefsSvc.server.getMacOSVersion() ?? 11,
      macOSMinorVersion: PrefsSvc.server.getMacOSMinorVersion() ?? 0,
      serverVersion: PrefsSvc.server.getServerVersion() ?? "0.0.0",
      serverVersionCode: PrefsSvc.server.getServerVersionCode() ?? 0,
      apiVersions: PrefsSvc.server.getApiVersions(),
      serverBuildVersion: PrefsSvc.server.getServerBuildVersion(),
    );

    if (!headless && Capabilities.isMobileOs) {
      // Parallelize independent operations
      try {
        await Future.wait([
          LocalAuthentication().isDeviceSupported().then((value) => _canAuthenticate = value),
          settings.getDisplayMode().then((mode) {
            if (mode != DisplayMode.auto) {
              FlutterDisplayMode.setPreferredMode(mode);
            }
          }),
        ]);
      } catch (e, s) {
        Logger.warn(
          "Failed to apply display mode or biometric check at startup",
          error: e,
          trace: s,
          tag: 'SettingsService',
        );
      }
      // system appearance
      if (settings.immersiveMode.value) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeRight,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.portraitUp,
        if (settings.allowUpsideDownRotation.value) DeviceOrientation.portraitDown,
      ]);
    }
    // launch at startup - defer this so it doesn't block startup.
    // Main isolate only: the engine aborts if a background isolate exits before Windows Hello replies
    if (Capabilities.isDesktopOs && !headless) {
      Future.microtask(() async {
        if (Capabilities.isWindows) {
          try {
            _canAuthenticate = await LocalAuthentication().isDeviceSupported();
          } catch (_) {}
        }
        settings.launchAtStartup.value = await setupLaunchAtStartup(
          settings.launchAtStartup.value,
          settings.launchAtStartupMinimized.value,
        );
      });
    }

    initCompleted.complete();
  }

  /// Returns true if LaunchAtStartup is enabled and false if it is disabled
  Future<bool> setupLaunchAtStartup(bool launchAtStartup, bool minimized) async {
    // Can't use fs here because it hasn't been initialized yet
    LaunchAtStartup.setup((await PackageInfo.fromPlatform()).appName, minimized);
    try {
      if (launchAtStartup) {
        return await LaunchAtStartup.enable();
      }
      await LaunchAtStartup.disable();
    } catch (e, s) {
      Logger.error('Failed to set launch at startup', error: e, trace: s, tag: 'SettingsService');
    }
    return false;
  }

  Future<void> loadFcmDataFromDatabase() async {
    final stored = await FcmRepo.getFcmData();
    if (stored != null && !stored.isNull) {
      fcmData = stored;
      return;
    }

    fcmData = FCMData(
      projectID: PrefsSvc.firebase.getProjectID(),
      storageBucket: PrefsSvc.firebase.getStorageBucket(),
      apiKey: PrefsSvc.firebase.getApiKey(),
      firebaseURL: PrefsSvc.firebase.getFirebaseURL(),
      clientID: PrefsSvc.firebase.getClientID(),
      applicationID: PrefsSvc.firebase.getApplicationID(),
    );
  }

  Future<void> updateDisplayMode() async {
    if (Capabilities.isMobileOs) {
      try {
        final mode = await settings.getDisplayMode();
        FlutterDisplayMode.setPreferredMode(mode);
      } catch (e, s) {
        Logger.warn("Failed to update display mode", error: e, trace: s, tag: 'SettingsService');
      }
    }
  }

  Future<FCMData> saveFcmData(FCMData data, {bool wait = false}) async {
    final saved = await FcmRepo.saveFcmData(data);
    fcmData = saved;

    final prefsFuture = PrefsSvc.firebase.saveConfig(
      projectID: saved.projectID,
      storageBucket: saved.storageBucket,
      apiKey: saved.apiKey,
      firebaseURL: saved.firebaseURL,
      clientID: saved.clientID,
      applicationID: saved.applicationID,
    );
    if (wait) {
      await prefsFuture;
    } else {
      unawaited(prefsFuture);
    }

    return saved;
  }

  Future<FCMData> saveFCMData(FCMData data) => saveFcmData(data, wait: true);

  Future<void> deleteFcmData() async {
    await FcmRepo.clearFcmData();
    await PrefsSvc.firebase.clearConfig();
    fcmData = FCMData();
  }

  Future<Map<String, dynamic>> getServerDetailsDict() async {
    final response = await HttpSvc.server.info();
    if (response.statusCode == 200) {
      final List<String> toSave = [];
      if (settings.iCloudAccount.isEmpty && response.data['data']['detected_icloud'] is String) {
        settings.iCloudAccount.value = response.data['data']['detected_icloud'];
        toSave.add('iCloudAccount');
      }

      if (response.data['data']['private_api'] is bool) {
        settings.serverPrivateAPI.value = response.data['data']['private_api'];
        toSave.add('serverPrivateAPI');
      }

      final details = ServerDetails.fromServerInfo(response.data['data']);
      await _saveServerDetails(details);

      if (toSave.isNotEmpty) {
        await settings.saveManyAsync(toSave);
      }

      return details.toMap();
    }

    // Empty rather than defaults, which would overwrite what's known about the server
    return {};
  }

  /// Fetches server details via HTTP (main isolate), updates [serverDetails],
  /// and persists values to [PrefsSvc]. Also handles [iCloudAccount] and
  /// [serverPrivateAPI] side effects.
  /// Used during the first-time setup flow.
  Future<ServerDetails> fetchServerDetails() async {
    final detailsDict = await getServerDetailsDict();
    final details = detailsDict.isEmpty
        ? const ServerDetails(macOSVersion: 11, macOSMinorVersion: 0, serverVersion: "0.0.0", serverVersionCode: 0)
        : ServerDetails.fromMap(detailsDict);
    _serverDetails.value = details;
    return details;
  }

  /// Offers to turn on Private API features, once, when the server has them set up but the client doesn't.
  ///
  /// Called from the conversation list rather than during setup, because the popup needs a finished setup
  /// and a conversation list to navigate back from.
  Future<void> showPrivateApiTipIfNeeded() async {
    if (!settings.finishedSetup.value ||
        settings.enablePrivateAPI.value ||
        settings.serverPrivateAPI.value != true ||
        PrefsSvc.server.hasSeenPrivateApiEnableTip() ||
        _showingPapiPopup) {
      return;
    }
    await _showPapiPopup();
  }

  /// Refreshes [serverDetails] in the background via [ServerInterface]
  /// (routes through the GlobalIsolate on all platforms). Updates [serverDetails]
  /// and persists the new values to [PrefsSvc]. Safe to call fire-and-forget.
  Future<void> refreshServerDetails() async {
    try {
      await updateServerDetails(await ServerInterface.getServerDetails());
    } catch (e, s) {
      Logger.warn("Failed to refresh server details", error: e, trace: s, tag: 'SettingsService');
    }
  }

  /// Caches and persists [details] fetched elsewhere, so the cache doesn't keep showing the previous server.
  Future<void> updateServerDetails(ServerDetails details) async {
    _serverDetails.value = details;
    await _saveServerDetails(details);
  }

  Future<void> _saveServerDetails(ServerDetails details) async {
    await PrefsSvc.server.setServerDetails(
      macOSVersion: details.macOSVersion,
      macOSMinorVersion: details.macOSMinorVersion,
      serverVersion: details.serverVersion,
      serverVersionCode: details.serverVersionCode,
      apiVersions: details.apiVersions,
      serverBuildVersion: details.serverBuildVersion ?? "",
    );
  }

  /// Returns the current cached [ServerDetails].
  ServerDetails getServerDetails() => _serverDetails.value;

  Future<void> _showPapiPopup() async {
    final ScrollController controller = ScrollController();
    if (_showingPapiPopup) Navigator.of(Get.context!).pop();
    _showingPapiPopup = true;
    await showBBDialog(
      context: Get.context!,
      barrierDismissible: false,
      title: "Private API Features",
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: min(Get.context!.height / 3, Get.context!.height - 300)),
            child: ScrollbarWrapper(
              controller: controller,
              showScrollbar: true,
              child: SingleChildScrollView(
                controller: controller,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("You've enabled Private API Features on your server!"),
                    const SizedBox(height: 10),
                    const Text("Private API features give you the ability to:"),
                    const Text(" - Send & Receive typing indicators"),
                    const Text(" - Send tapbacks, effects, and mentions"),
                    const Text(" - Send messages with subject lines"),
                    if (_serverDetails.value.isMinBigSur) const Text(" - Send replies"),
                    if (_serverDetails.value.isMinVentura) const Text(" - Edit & Unsend messages"),
                    const SizedBox(height: 10),
                    const Text(" - Mark chats read on the Mac server"),
                    if (_serverDetails.value.isMinVentura) const Text(" - Mark chats as unread on the Mac server"),
                    const SizedBox(height: 10),
                    const Text(" - Rename group chats"),
                    const Text(" - Add & remove people from group chats"),
                    if (_serverDetails.value.isMinBigSur) const Text(" - Change the group chat photo"),
                    if (_serverDetails.value.isMinBigSur) const SizedBox(height: 10),
                    if (_serverDetails.value.isMinMonterey) const Text(" - View Focus statuses"),
                    if (_serverDetails.value.isMinBigSur) const Text(" - Use Find My Friends"),
                    if (_serverDetails.value.isMinBigSur) const Text(" - Be notified of incoming FaceTime calls"),
                    if (_serverDetails.value.isMinVentura) const Text(" - Answer FaceTime calls (experimental)"),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.center,
                child: ElevatedButton(
                  onPressed: () async {
                    await PrefsSvc.server.markPrivateApiEnableTipShown();
                    if (Get.context == null) return;
                    Navigator.of(Get.context!, rootNavigator: true).pop();
                    NavigationSvc.openSettings(initialPage: PrivateAPIPanel(enablePrivateAPIonInit: true));
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text("Enable Private API Features", textScaler: TextScaler.linear(1.2)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.center,
                child: TextButton(
                  onPressed: () async {
                    await PrefsSvc.server.markPrivateApiEnableTipShown();
                    if (Get.context == null) return;
                    Navigator.of(Get.context!, rootNavigator: true).pop();
                  },
                  child: const Text("Don't ask again"),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    _showingPapiPopup = false;
  }

  /// Returns the current cached [ServerDetails].
  ServerDetails get serverDetails => _serverDetails.value;

  /// [serverDetails] to listen to (with `ever`), e.g. to recheck something whenever the server changes
  Rx<ServerDetails> get serverDetailsChanges => _serverDetails;

  /// Several attachments can go as one message: the server takes attachment parts, and they need the Private API.
  bool get canSendAttachmentsTogether =>
      serverDetails.supportsMultiAttachmentSend &&
      settings.enablePrivateAPI.value &&
      settings.privateAPIAttachmentSend.value;

  /// Group chats can be created on macOS <= Catalina or
  /// if the Private API is enabled, and the server supports it (v1.8.0).
  bool canCreateGroupChat() {
    return canCreateGroupChatSync();
  }

  /// Group chats can be created on macOS <= Catalina or
  /// if the Private API is enabled, and the server supports it (v1.8.0).
  bool canCreateGroupChatSync() {
    bool papiEnabled = settings.enablePrivateAPI.value;
    return (_serverDetails.value.supportsCreateGroupChat && papiEnabled) || !_serverDetails.value.isMinBigSur;
  }

  Future<Map<String, dynamic>> getServerUpdateDict() async {
    final response = await HttpSvc.server.checkUpdate();
    if (response.statusCode == 200) {
      bool available = response.data['data']['available'] ?? false;
      Map<String, dynamic> metadata = response.data['data']['metadata'] ?? {};

      return {'available': available, 'metadata': metadata};
    }

    return {'available': false, 'metadata': <String, dynamic>{}};
  }

  Future<ServerUpdateInfo> checkForServerUpdate() async {
    final updateDict = await getServerUpdateDict();
    final metadata = updateDict['metadata'] as Map<String, dynamic>;

    return ServerUpdateInfo(
      available: updateDict['available'] as bool,
      version: metadata['version'] as String?,
      releaseDate: metadata['release_date'] as String?,
      releaseName: metadata['release_name'] as String?,
    );
  }

  Future<void> checkServerUpdate() async {
    late ServerUpdateInfo updateInfo;
    if (Capabilities.isAndroid) {
      updateInfo = await ServerInterface.checkForServerUpdate();
    } else {
      updateInfo = await checkForServerUpdate();
    }

    if (!updateInfo.available ||
        (updateInfo.version != null && PrefsSvc.server.getServerUpdateCheckVersion() == updateInfo.version)) {
      return;
    }

    showBBDialog(
      context: Get.context!,
      title: "Server Update Check",
      content: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(height: 15.0),
          Text(updateInfo.available ? "Updates available:" : "Your server is up-to-date!"),
          const SizedBox(height: 15.0),
          if (updateInfo.version != null)
            Text(
              "Version: ${updateInfo.version ?? "Unknown"}\nRelease Date: ${updateInfo.releaseDate ?? "Unknown"}\nRelease Name: ${updateInfo.releaseName ?? "Unknown"}\n\nWarning: Installing the update will briefly disconnect you.",
            ),
        ],
      ),
      actions: [
        BBDialogAction(
          text: "OK",
          onPressed: () async {
            if (updateInfo.version != null) {
              await PrefsSvc.server.setServerUpdateCheckVersion(updateInfo.version!);
            }
            Navigator.of(Get.context!, rootNavigator: true).pop();
          },
        ),
        BBDialogAction(
          text: "Install",
          isDefault: true,
          onPressed: () async {
            if (updateInfo.version != null) {
              await PrefsSvc.server.setServerUpdateCheckVersion(updateInfo.version!);
            }
            HttpSvc.server.installUpdate();
            Navigator.of(Get.context!, rootNavigator: true).pop();
          },
        ),
      ],
    );
  }

  /// The newest GitHub release for this platform. With a [channel] (Android) it's the newest on that track with an APK
  /// to install; without one it's the desktop check.
  Future<Map<String, dynamic>> getAppUpdateDict({AppUpdateChannel? channel}) =>
      channel != null ? _getChannelUpdateDict(channel) : _getDesktopUpdateDict();

  Future<Map<String, dynamic>> _getDesktopUpdateDict() async {
    // Platform-only tags (v2.1.3+desktop.93, v2.1.5+android.95) are skipped by the other platform.
    final release = await _findAppRelease(
      (release) {
        if (release.isPrerelease ?? false) return false;
        final tag = _parseReleaseTag(release.tagName!);
        if (_parseVersion(tag.version) == null) return false;
        if (Capabilities.isDesktopOs && release.tagName!.contains('+') && release.tagName!.split('+').last.contains('android')) {
          return false;
        }
        return true;
      },
    );
    if (release == null) return _updateDict(available: false);

    final tag = _parseReleaseTag(release.tagName!);
    final latest = _parseVersion(tag.version);
    final installed = _parseVersion(FilesystemSvc.packageInfo.version);
    if (latest == null || installed == null) return _updateDict(available: false);
    final available =
        installed < latest &&
        PrefsSvc.server.getClientUpdateCheckCode() != tag.code &&
        await _isReleaseInStore(latest);
    return _updateDict(available: available, release: release, tag: tag);
  }

  /// Never available on a Play install, which updates through [_checkPlayUpdate].
  Future<Map<String, dynamic>> _getChannelUpdateDict(AppUpdateChannel channel) async {
    if (!Capabilities.isAndroid || await StoreChecker.getSource == Source.IS_INSTALLED_FROM_PLAY_STORE) {
      return _updateDict(available: false);
    }

    ReleaseAsset? apk;
    final installed = _parseVersion(FilesystemSvc.packageInfo.version);
    if (installed == null) return _updateDict(available: false);
    final release = await _findAppRelease((release) {
      final tag = _parseReleaseTag(release.tagName!);
      final version = _parseVersion(tag.version);
      if (version == null) return false;
      if (tag.isDesktopRelease) return false;
      if (!channel.matches(release.tagName!, isPrerelease: release.isPrerelease ?? false)) return false;
      // A fix for an older version can have a higher build number than a newer version's beta
      if (version < installed) return false;
      apk = release.assets?.firstWhereOrNull((asset) => (asset.name ?? '').toLowerCase().endsWith('.apk'));
      return apk != null;
    });
    if (release == null) return _updateDict(available: false);

    final tag = _parseReleaseTag(release.tagName!);
    // android/app/build.gradle adds 20002000 to the build number for the version code
    final rawBuild = int.tryParse(FilesystemSvc.packageInfo.buildNumber) ?? 0;
    final build = rawBuild >= 20002000 ? rawBuild - 20002000 : rawBuild % 1000;
    return _updateDict(
      available: (int.tryParse(tag.code) ?? 0) > build,
      release: release,
      tag: tag,
      buildNumber: build.toString(),
      apk: apk,
    );
  }

  /// The newest published release that passes [test]
  Future<Release?> _findAppRelease(bool Function(Release release) test) async {
    final github = GitHub();
    try {
      final releases = github.repositories.listReleases(RepositorySlug('bluebubblesapp', 'bluebubbles-app'));
      await for (final release in releases) {
        if (!(release.isDraft ?? false) && release.tagName != null && test(release)) return release;
      }
      return null;
    } finally {
      github.dispose();
    }
  }

  ({String version, String code, bool isDesktopRelease}) _parseReleaseTag(String tagName) {
    final plusIdx = tagName.indexOf('+');
    final versionPart = (plusIdx == -1 ? tagName : tagName.substring(0, plusIdx)).replaceAll("v", "");
    final build = plusIdx == -1 ? '' : tagName.substring(plusIdx + 1);
    return (
      version: versionPart,
      // The build after the "+", without a platform prefix: v2.1.5+95 and v2.1.5+android.95 are both 95
      code: build.isEmpty ? '' : build.split('-').first.split('.').last,
      isDesktopRelease: build.contains('desktop'),
    );
  }

  /// The three numbers of [version], leaving out a suffix such as the "-b.6" of the old tag v2.0.0-b.6.
  Version? _parseVersion(String version) {
    final parts = version.split("-").first.split(".");
    if (parts.length < 3) return null;
    final major = int.tryParse(parts[0]);
    final minor = int.tryParse(parts[1]);
    final patch = int.tryParse(parts[2]);
    if (major == null || minor == null || patch == null) return null;
    return Version(major, minor, patch);
  }

  Map<String, dynamic> _updateDict({
    required bool available,
    Release? release,
    ({String version, String code, bool isDesktopRelease})? tag,
    String buildNumber = "",
    ReleaseAsset? apk,
  }) {
    return {
      'available': available,
      'latestRelease': release,
      'isDesktopRelease': tag?.isDesktopRelease ?? false,
      'parsedVersion': {
        'version': tag?.version ?? "",
        'code': tag?.code ?? "",
        'build': buildNumber,
      },
      'apkDownloadUrl': apk?.browserDownloadUrl,
      'apkAssetName': apk?.name,
      'apkSizeBytes': apk?.size,
    };
  }

  /// Store listings lag behind GitHub releases, so only report an update once the install's store has it.
  Future<bool> _isReleaseInStore(Version release) async {
    if (!isSnap && !isFlatpak) return true;
    try {
      final dio = Dio();
      String? storeVersion;
      if (isSnap) {
        final res = await dio.get(
          "https://api.snapcraft.io/v2/snaps/info/bluebubbles?fields=version",
          options: Options(headers: {'Snap-Device-Series': '16'}),
        );
        storeVersion =
            (res.data['channel-map'] as List).firstWhere((e) => e['channel']['name'] == 'stable')['version'] as String;
      } else {
        final res = await dio.get("https://flathub.org/api/v2/appstream/app.bluebubbles.BlueBubbles");
        storeVersion = res.data['releases'][0]['version'] as String;
      }
      final parts = storeVersion.split('.').map(int.parse).toList();
      return Version(parts[0], parts[1], parts[2]) >= release;
    } catch (e, s) {
      Logger.warn("Failed to check store version", error: e, trace: s);
      return false;
    }
  }

  /// Play installs can't use GitHub releases, so Play downloads the update in the background instead.
  Future<void> _checkPlayUpdate() async {
    try {
      final info = await play.InAppUpdate.checkForUpdate();
      final versionCode = info.availableVersionCode;
      if (info.updateAvailability != play.UpdateAvailability.updateAvailable ||
          !info.flexibleUpdateAllowed ||
          versionCode == null ||
          PrefsSvc.server.getClientUpdateCheckCode() == versionCode.toString()) {
        return;
      }
      // Play only reports a version code, not a version name.
      _showUpdateDialog(
        code: versionCode.toString(),
        version: null,
        release: null,
        actionText: "Install",
        onAction: () async {
          try {
            if (await play.InAppUpdate.startFlexibleUpdate() != play.AppUpdateResult.success) return;
            showSnackbar(
              "Update Downloaded",
              "Restart BlueBubbles to finish updating",
              durationMs: 10000,
              actionLabel: "Restart",
              onAction: () => play.InAppUpdate.completeFlexibleUpdate(),
            );
          } catch (e, s) {
            Logger.warn("Failed to start Play Store update", error: e, trace: s);
          }
        },
      );
    } catch (e, s) {
      Logger.warn("Failed to check Play Store for updates", error: e, trace: s);
    }
  }

  /// Store-signed MSIX installs can't upgrade from GitHub builds, so hand the update to the Store's install dialog.
  Future<void> _checkMsStoreUpdate() async {
    const channel = MethodChannel('bluebubbles/store');
    try {
      final storeVersion = await channel.invokeMethod<String>('checkUpdate');
      if (storeVersion == null || PrefsSvc.server.getClientUpdateCheckCode() == storeVersion) return;
      _showUpdateDialog(
        code: storeVersion,
        version: storeVersion.split('.').take(3).join('.'),
        release: null,
        actionText: "Install",
        onAction: () async {
          try {
            await channel.invokeMethod('installUpdate');
          } catch (e, s) {
            Logger.warn("Failed to start Microsoft Store update", error: e, trace: s);
          }
        },
      );
    } catch (e, s) {
      Logger.warn("Failed to check Microsoft Store for updates", error: e, trace: s);
    }
  }

  /// [code] is saved on either button so each version is only offered once. [onAction] runs after the dialog closes.
  void _showUpdateDialog({
    required String code,
    required String? version,
    required Release? release,
    required String actionText,
    required Future<void> Function() onAction,
  }) {
    showBBDialog(
      context: Get.context!,
      title: "App Update Check",
      content: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(height: 15.0),
          const Text("Updates available:"),
          const SizedBox(height: 15.0),
          Text(
            [
              if (version != null) "Version: $version",
              if (release != null) "Release Date: ${buildDate(release.createdAt)}",
              if (release != null) "Release Name: ${release.name}",
            ].join("\n"),
          ),
        ],
      ),
      actions: [
        BBDialogAction(
          text: actionText,
          onPressed: () async {
            await PrefsSvc.server.setClientUpdateCheckCode(code);
            Navigator.of(Get.context!, rootNavigator: true).pop();
            await onAction();
          },
        ),
        BBDialogAction(
          text: "OK",
          isDefault: true,
          onPressed: () async {
            await PrefsSvc.server.setClientUpdateCheckCode(code);
            Navigator.of(Get.context!, rootNavigator: true).pop();
          },
        ),
      ],
    );
  }

  /// On Android this respects the schedule and track from Settings' App Updates page, unless Play handles updates
  Future<void> checkClientUpdate() async {
    if (Capabilities.isAndroid) {
      if (await StoreChecker.getSource == Source.IS_INSTALLED_FROM_PLAY_STORE) return _checkPlayUpdate();
      return UpdateSvc.checkForUpdate();
    }
    if (isStoreMsix) return _checkMsStoreUpdate();
    final updateInfo = AppUpdateInfo.fromMap(await getAppUpdateDict());
    if (!updateInfo.available) return;

    _showUpdateDialog(
      code: updateInfo.code,
      version: updateInfo.version,
      release: updateInfo.latestRelease,
      actionText: "Download",
      onAction: () async {
        final url = isSnap
            ? "https://snapcraft.io/bluebubbles"
            : isFlatpak
            ? "https://flathub.org/apps/app.bluebubbles.BlueBubbles"
            : updateInfo.latestRelease?.htmlUrl ?? "https://github.com/BlueBubblesApp/bluebubbles-app/releases";
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      },
    );
  }
}
