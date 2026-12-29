import 'dart:async';
import 'dart:math';

import 'package:bluebubbles/app/layouts/chat_selector_view/chat_selector_view.dart';
import 'package:bluebubbles/app/layouts/conversation_list/widgets/tile/conversation_tile.dart';
import 'package:bluebubbles/app/layouts/conversation_details/dialogs/sync_time_range_dialog.dart';
import 'package:bluebubbles/app/layouts/settings/dialogs/sync_dialog.dart';
import 'package:bluebubbles/app/layouts/settings/pages/misc/cache_tuning_panel.dart';
import 'package:bluebubbles/app/layouts/settings/pages/misc/handle_audit_panel.dart';
import 'package:bluebubbles/app/layouts/settings/pages/misc/soft_deleted_chats_panel.dart';
import 'package:bluebubbles/app/layouts/settings/pages/misc/logging_panel.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/log_level_selector.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/next_button.dart';
import 'package:bluebubbles/app/layouts/setup/setup_view.dart';
import 'package:bluebubbles/app/layouts/startup/database_migration_screen.dart';
import 'package:bluebubbles/app/wrappers/titlebar_wrapper.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/migration/objectbox_to_drift_migrator.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/backend/settings_helpers.dart';
import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/utils/file_utils.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/settings_widgets.dart';
import 'package:bluebubbles/services/backend/sync/server_v2_migrations.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/share.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:universal_io/io.dart';
import 'package:url_launcher/url_launcher.dart';

class TroubleshootPanel extends StatefulWidget {
  const TroubleshootPanel({super.key});

  @override
  State<StatefulWidget> createState() => _TroubleshootPanelState();
}

class _TroubleshootPanelState extends State<TroubleshootPanel> with ThemeHelpers, WidgetsBindingObserver {
  final RxnBool resyncingHandles = RxnBool();
  final RxnBool resyncingChats = RxnBool();
  final RxInt logFileCount = 0.obs;
  final RxInt logFileSize = 0.obs;
  final RxInt crashDumpCount = 0.obs;
  final RxBool optimizationsDisabled = false.obs;
  final RxBool hasLegacyBackup = false.obs;
  final RxInt legacyBackupSizeBytes = 0.obs;
  final RxBool deletingLegacyBackup = false.obs;
  final Rx<DatabaseStorageEngine> activeStorageEngine = Database.activeEngine.obs;

  bool isExportingLogs = false;

  @override
  void initState() {
    super.initState();
    _refreshLogStats();
    WidgetsBinding.instance.addObserver(this);
    _refreshBatteryOptimizationStatus();
    _refreshLegacyBackupStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Toggling the exemption happens in the system settings app, so the only signal we
    // get that it changed is coming back to the foreground.
    if (state == AppLifecycleState.resumed) _refreshBatteryOptimizationStatus();
  }

  Future<void> _refreshBatteryOptimizationStatus() async {
    if (!Capabilities.isAndroid) return;
    final isDisabled = await isBatteryOptimizationDisabled();
    if (!mounted) return;
    optimizationsDisabled.value = isDisabled;
  }

  Future<void> _refreshLegacyBackupStatus() async {
    if (!Capabilities.hasLocalFileSystem) return;
    try {
      final String appDocDirPath = FilesystemSvc.appDocDir.path;
      final bool exists = await ObjectBoxToDriftMigrator.hasLegacyBackup(appDocDirPath);
      final int sizeBytes = exists ? await ObjectBoxToDriftMigrator.getLegacyBackupSizeBytes(appDocDirPath) : 0;
      if (!mounted) return;
      hasLegacyBackup.value = exists;
      legacyBackupSizeBytes.value = sizeBytes;
    } catch (e, s) {
      Logger.error('Failed to check legacy ObjectBox backup status', error: e, trace: s, tag: 'TroubleshootPanel');
    }
  }

  String _formatBackupSize(int bytes) {
    if (bytes < 1024) return "$bytes B";
    final double kb = bytes / 1024;
    if (kb < 1024) return "${kb.toStringAsFixed(1)} KB";
    final double mb = kb / 1024;
    if (mb < 1024) return "${mb.toStringAsFixed(1)} MB";
    final double gb = mb / 1024;
    return "${gb.toStringAsFixed(2)} GB";
  }

  Future<void> _deleteLegacyBackup() async {
    if (!Capabilities.hasLocalFileSystem || deletingLegacyBackup.value) return;

    final String formattedSize = _formatBackupSize(legacyBackupSizeBytes.value);
    final bool? confirmed = await showBBDialog<bool>(
      context: context,
      title: "Delete Legacy ObjectBox Backup?",
      body:
          "This will permanently delete the old ObjectBox database backup ($formattedSize) "
          "from this device. Your current database will not be affected. This cannot be undone.",
      bodyTextAlign: TextAlign.center,
      actions: [
        BBDialogAction(text: "Cancel", onPressed: () => Navigator.of(context, rootNavigator: true).pop(false)),
        BBDialogAction(
          text: "Delete",
          isDestructive: true,
          color: Colors.redAccent,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );

    if (confirmed != true) return;

    deletingLegacyBackup.value = true;
    try {
      await ObjectBoxToDriftMigrator.deleteLegacyBackup(FilesystemSvc.appDocDir.path);
      await _refreshLegacyBackupStatus();
      showSnackbar(
        "Legacy Backup Deleted",
        "Deleted legacy ObjectBox backup ($formattedSize).",
        type: SnackbarType.success,
      );
    } catch (ex, stacktrace) {
      Logger.error("Failed to delete legacy ObjectBox backup!", error: ex, trace: stacktrace, tag: 'TroubleshootPanel');
      showSnackbar(
        "Failed to Delete Backup",
        "Failed to delete legacy ObjectBox backup: ${ex.toString()}",
        type: SnackbarType.error,
      );
    } finally {
      if (mounted) deletingLegacyBackup.value = false;
    }
  }

  Future<void> _openDatabaseSwitch(DatabaseStorageEngine targetEngine) async {
    final sourceEngine = Database.activeEngine;
    if (!Capabilities.hasLocalFileSystem) return;
    if (!StorageMigrationService.canMigrate(from: sourceEngine, to: targetEngine)) return;
    final appDocDirPath = FilesystemSvc.appDocDir.path;

    Future<void> quiesceLiveTraffic() async {
      if (GetIt.I.isRegistered<SocketService>()) {
        SocketSvc.disconnect();
      }
      if (GetIt.I.isRegistered<SyncService>()) {
        await SyncSvc.quiesceForDatabaseSwitch();
      }
      if (GetIt.I.isRegistered<IncomingMessageHandler>()) {
        await IncomingMsgHandler.pauseAndDrain();
      }
      if (GetIt.I.isRegistered<OutgoingMessageHandler>()) {
        await OutgoingMsgHandler.waitForIdle();
      }
      await ChatsSvc.countSub?.cancel();
      ChatsSvc.countSub = null;
      await Database.stopBackgroundIsolates();
      await Database.close();
    }

    Future<void> resumeLiveTraffic({bool triggerCatchUpSync = false}) async {
      if (GetIt.I.isRegistered<IncomingMessageHandler>()) {
        IncomingMsgHandler.resume();
      }
      if (GetIt.I.isRegistered<SocketService>()) {
        SocketSvc.resumeConnection();
        SocketSvc.startSocket();
      }
      if (triggerCatchUpSync && GetIt.I.isRegistered<SyncService>()) {
        unawaited(SyncSvc.startIncrementalSync(catchUp: true));
      }
    }

    Future<void> reopenSourceFallback() async {
      try {
        await Database.init(engineOverride: sourceEngine);
        ChatsSvc.initDbWatchers();
      } catch (e, s) {
        Logger.error(
          'Failed to reopen ${sourceEngine.displayName} after interrupted migration',
          error: e,
          trace: s,
          tag: 'TroubleshootPanel',
        );
      } finally {
        await resumeLiveTraffic(triggerCatchUpSync: false);
      }
    }

    Future<void> clearAllPerChatControllers() async {
      if (Get.context != null) {
        NavigationSvc.closeAllConversationView(Get.context!);
      }
      final guids = ChatsSvc.chatStates.keys.toList();
      for (final guid in guids) {
        if (Get.isRegistered<MessagesService>(tag: guid)) {
          await Get.delete<MessagesService>(tag: guid, force: true);
        }
        if (Get.isRegistered<ConversationViewController>(tag: guid)) {
          await Get.delete<ConversationViewController>(tag: guid, force: true);
        }
        for (final tileTag in [guid, '$guid-pinned']) {
          if (Get.isRegistered<ConversationTileController>(tag: tileTag)) {
            await Get.delete<ConversationTileController>(tag: tileTag, force: true);
          }
        }
      }
    }

    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (routeContext) => DatabaseMigrationScreen(
          sourceEngine: sourceEngine,
          targetEngine: targetEngine,
          onMigrate: (onProgress) async {
            // Pause live socket/handlers/sync and release all DB handles before
            // migrating so staging swaps & archive steps succeed on every OS.
            await quiesceLiveTraffic();

            try {
              final result = await StorageMigrationService.migrate(
                from: sourceEngine,
                to: targetEngine,
                appDocDirPath: appDocDirPath,
                onProgress: onProgress,
              );
              if (result.success) {
                // Persist target engine immediately upon commit so a crash or unmount
                // before onMigrationComplete still boots into the committed database.
                if (GetIt.I.isRegistered<SharedPreferencesService>()) {
                  await PrefsSvc.database.setStorageEngine(targetEngine.key);
                  if (targetEngine == DatabaseStorageEngine.drift) {
                    await PrefsSvc.database.setDriftMigrationComplete(true);
                  }
                }
              } else {
                await reopenSourceFallback();
              }
              return result;
            } catch (_) {
              await reopenSourceFallback();
              rethrow;
            }
          },
          onMigrationComplete: (_) async {
            try {
              await clearAllPerChatControllers();
              await Database.switchStorageEngine(targetEngine);
              ChatsSvc.activeChat = null;
              HandleSvc.reset();
              await ChatsSvc.init(force: true);
              if (GetIt.I.isRegistered<CustomGroupsService>()) {
                await CustomGroupsSvc.refresh();
              }
              if (GetIt.I.isRegistered<ThemesService>()) {
                await ThemeSvc.init();
              }
              await resumeLiveTraffic(triggerCatchUpSync: true);
            } catch (_) {
              await reopenSourceFallback();
              rethrow;
            }
            if (routeContext.mounted) {
              Navigator.of(routeContext).pop();
            }
            if (mounted) {
              activeStorageEngine.value = Database.activeEngine;
              await _refreshLegacyBackupStatus();
            }
            showSnackbar(
              "Database Switched",
              "Successfully migrated and switched to ${targetEngine.displayName}.",
              type: SnackbarType.success,
            );
          },
          onStartFresh: () async {
            await quiesceLiveTraffic();
            try {
              await clearAllPerChatControllers();
              if (sourceEngine == DatabaseStorageEngine.objectbox) {
                await ObjectBoxToDriftMigrator.archiveLegacyStore(appDocDirPath);
              }
              await Database.switchStorageEngine(targetEngine);
              await Database.resetMessagingData();
              if (!SettingsSvc.fcmData.isNull) {
                await FcmRepo.saveFcmData(SettingsSvc.fcmData);
              }
              ChatsSvc.activeChat = null;
              ChatsSvc.reset();
              HandleSvc.reset();
              if (GetIt.I.isRegistered<CustomGroupsService>()) {
                await CustomGroupsSvc.refresh();
              }
              if (GetIt.I.isRegistered<ThemesService>()) {
                await ThemeSvc.init();
              }

              StartupTasks.startFreshResyncOnly = true;
              await PrefsSvc.database.setStartFreshResyncOnly(true);
              SettingsSvc.settings.finishedSetup.value = false;
              await SettingsSvc.settings.saveOneAsync('finishedSetup');
              if (GetIt.I.isRegistered<IncomingMessageHandler>()) {
                IncomingMsgHandler.resume();
              }

              Get.offAll(
                () => const PopScope(canPop: false, child: TitleBarWrapper(child: SetupView(resyncOnly: true))),
                duration: Duration.zero,
                transition: Transition.noTransition,
              );
            } catch (_) {
              await reopenSourceFallback();
              rethrow;
            }
          },
        ),
      ),
    );

    if (mounted) {
      activeStorageEngine.value = Database.activeEngine;
      await _refreshLegacyBackupStatus();
    }
  }

  void _refreshLogStats() {
    if (!Capabilities.hasLocalFileSystem) return;
    int count = 0;
    int dumps = 0;
    int sizeKb = 0;

    final Directory logDir = Directory(Logger.logDir);
    if (logDir.existsSync()) {
      for (final file in logDir.listSync().whereType<File>()) {
        final bool isLog = file.path.endsWith(".log");
        if (!isLog && !file.path.endsWith(".dmp")) continue;
        final int size = file.statSync().size;
        // Clear Logs empties the latest files instead of deleting them, since they're open; those aren't logs.
        if (size == 0) continue;
        if (isLog) {
          count++;
        } else {
          dumps++;
        }
        sizeKb += size ~/ 1024;
      }
    }

    logFileCount.value = count;
    crashDumpCount.value = dumps;
    logFileSize.value = sizeKb;
  }

  Future<void> _runServerV2Migrations() async {
    final step = "Checking messages...".obs;
    final progress = RxnDouble();
    unawaited(
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: Obx(() => BBProgressDialog(title: step.value, progress: progress.value)),
        ),
      ),
    );
    int? filled;
    try {
      filled = await ServerV2Migrations.run(
        onProgress: (s, p, {completed, total}) {
          step.value = s;
          progress.value = p;
        },
      );
    } catch (e, s) {
      Logger.error('Updating messages from the server failed', error: e, trace: s, tag: 'TroubleshootPanel');
    } finally {
      // The dialog can't be dismissed, so it has to come down however the pass ends
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
    if (filled == null) {
      showSnackbar("Not Updated", "Couldn't reach your server, or it isn't running v2.", type: SnackbarType.error);
    } else {
      showSnackbar("Messages Updated", "Updated $filled message(s).", type: SnackbarType.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool showServerContactsDebug = !Capabilities.hasNativeContacts;
    return SettingsScaffold(
      title: "Developer Tools",
      initialHeader: showServerContactsDebug ? "Contacts" : "Logging",
      iosSubtitle: iosSubtitle,
      materialSubtitle: materialSubtitle,
      tileColor: tileColor,
      headerColor: headerColor,
      bodySlivers: [
        SliverList(
          delegate: SliverChildListDelegate(<Widget>[
            if (showServerContactsDebug)
              SettingsSection(
                backgroundColor: tileColor,
                children: [
                  SettingsTile(
                    onTap: () async {
                      final RxList<String> log = <String>[].obs;
                      showBBDialog(
                        context: context,
                        title: "Fetching contacts...",
                        content: Container(
                          width: min(NavigationSvc.width(context) * 0.8, 560),
                          height: context.height / 3,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: context.theme.colorScheme.surface,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Obx(
                            () => ListView.builder(
                              itemCount: log.length,
                              itemBuilder: (context, index) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Text(
                                  log[index],
                                  style: context.theme.textTheme.bodySmall!.copyWith(
                                    color: context.theme.colorScheme.onSurface,
                                    fontFamily: "monospace",
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        actions: [
                          BBDialogAction(
                            text: "Close",
                            onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
                          ),
                        ],
                      );
                      await ContactsSvcV2.fetchNetworkContacts(
                        logger: (newLog) {
                          log.add(newLog);
                        },
                      );
                    },
                    leading: const SettingsLeadingIcon(
                      iosIcon: CupertinoIcons.group,
                      materialIcon: Icons.contacts,
                      containerColor: Colors.green,
                    ),
                    title: "Fetch Contacts With Verbose Logging",
                    subtitle:
                        "This will fetch contacts from the server with extra info to help devs debug contacts issues",
                  ),
                ],
              ),
            if (showServerContactsDebug)
              SettingsHeader(iosSubtitle: iosSubtitle, materialSubtitle: materialSubtitle, text: "Logging"),
            SettingsSection(
              backgroundColor: tileColor,
              children: [
                const LogLevelSelector(),
                SettingsTile(
                  title: "View Latest Log",
                  subtitle: "View the latest log file. Useful for debugging issues, in app.",
                  leading: const SettingsLeadingIcon(
                    iosIcon: CupertinoIcons.doc_append,
                    materialIcon: Icons.document_scanner_rounded,
                    containerColor: Colors.blueAccent,
                  ),
                  onTap: () {
                    NavigationSvc.pushSettings(context, const LoggingPanel());
                  },
                  trailing: const NextButton(),
                ),
                if (Capabilities.hasLocalFileSystem) const SettingsDivider(padding: EdgeInsets.only(left: 16.0)),
                if (Capabilities.hasLocalFileSystem)
                  Obx(
                    () => SettingsTile(
                      leading: const SettingsLeadingIcon(
                        iosIcon: CupertinoIcons.share_up,
                        materialIcon: Icons.share,
                        containerColor: Colors.green,
                      ),
                      title: "Download${Capabilities.hasNativeShare ? ' / Share' : ''} Logs",
                      subtitle:
                          "${logFileCount.value} log file(s)"
                          "${crashDumpCount.value > 0 ? " | ${crashDumpCount.value} crash dump(s)" : ""}"
                          " | ${logFileSize.value} KB",
                      onTap: () async {
                        _refreshLogStats();
                        if (logFileCount.value == 0) {
                          showSnackbar("No Logs", "There are no logs to download!", type: SnackbarType.error);
                          return;
                        }

                        if (isExportingLogs) return;
                        isExportingLogs = true;

                        try {
                          String filePath = await Logger.compressLogs();
                          final String fileName = File(filePath).uri.pathSegments.last;

                          // The save dialog goes through the file chooser portal, so this also works in the
                          // flatpak and snap sandboxes, which can't write to Downloads directly.
                          if (Capabilities.isDesktopOs) {
                            try {
                              final String? savedPath = await saveFileAs(
                                fileName: fileName,
                                // Throws on Linux without an XDG Downloads dir; the dialog's default is fine then.
                                initialDirectory: await FilesystemSvc.downloadsDirectory.then<String?>(
                                  (dir) => dir,
                                  onError: (_) => null,
                                ),
                                sourcePath: filePath,
                              );
                              if (savedPath == null) return;
                              showSnackbar("Logs Saved", "Saved $fileName.", type: SnackbarType.success);
                              await revealInFileManager(savedPath);
                            } finally {
                              // Copied to where the user chose, or they cancelled; either way it's no longer needed.
                              try {
                                File(filePath).deleteSync();
                              } catch (_) {}
                            }
                            return;
                          }

                          try {
                            await FilesystemSvc.saveToDownloads(File(filePath), mimeType: 'application/zip');
                            showSnackbar(
                              "Logs Saved",
                              "Saved $fileName to your Downloads folder.",
                              type: SnackbarType.success,
                            );
                          } catch (_) {
                            // saveToDownloads failed on Android — fall back to share sheet.
                            Share.files([filePath], mimeType: 'application/zip');
                          }
                        } catch (ex, stacktrace) {
                          Logger.error("Failed to export logs!", error: ex, trace: stacktrace);
                          showSnackbar(
                            "Failed to export logs!",
                            "Failed to export logs: ${ex.toString()}",
                            type: SnackbarType.error,
                          );
                        } finally {
                          isExportingLogs = false;
                          _refreshLogStats();
                        }
                      },
                    ),
                  ),
                if (Capabilities.isDesktopOs) const SettingsDivider(padding: EdgeInsets.only(left: 16.0)),
                if (Capabilities.isDesktopOs)
                  SettingsTile(
                    leading: const SettingsLeadingIcon(
                      iosIcon: CupertinoIcons.doc,
                      materialIcon: Icons.file_open,
                      containerColor: Colors.blueGrey,
                    ),
                    title: "Open Logs",
                    subtitle: Logger.logDir,
                    onTap: () async {
                      final File logFile = File(Logger.logDir);
                      if (logFile.existsSync()) {
                        logFile.createSync(recursive: true);
                      }
                      await launchUrl(Uri.file(logFile.path));
                    },
                  ),
                const SettingsDivider(padding: EdgeInsets.only(left: 16.0)),
                SettingsTile(
                  leading: const SettingsLeadingIcon(
                    iosIcon: CupertinoIcons.trash,
                    materialIcon: Icons.delete,
                    containerColor: Colors.redAccent,
                  ),
                  title: "Clear Logs",
                  subtitle: "Deletes all stored log files.",
                  onTap: () => showAreYouSure(
                    context,
                    title: "Clear Logs?",
                    content: const Text("This permanently deletes all stored log files and crash dumps."),
                    yesText: "Clear",
                    yesColor: context.theme.colorScheme.error,
                    yesIsDestructive: true,
                    onNo: () => Navigator.of(context, rootNavigator: true).pop(),
                    onYes: () {
                      Navigator.of(context, rootNavigator: true).pop();
                      Logger.clearLogs();
                      showSnackbar("Logs Cleared", "All logs have been deleted.", type: SnackbarType.success);
                      _refreshLogStats();
                    },
                  ),
                ),
                if (Capabilities.isDesktopOs) const SettingsDivider(),
                if (Capabilities.isDesktopOs)
                  SettingsTile(
                    leading: const SettingsLeadingIcon(
                      iosIcon: CupertinoIcons.folder,
                      materialIcon: Icons.folder,
                      containerColor: Colors.purple,
                    ),
                    title: "Open App Data Location",
                    subtitle: FilesystemSvc.appDocDir.path,
                    onTap: () async => await launchUrl(Uri.file(FilesystemSvc.appDocDir.path)),
                  ),
              ],
            ),
            if (Capabilities.isAndroid)
              SettingsHeader(iosSubtitle: iosSubtitle, materialSubtitle: materialSubtitle, text: "Optimizations"),
            if (Capabilities.isAndroid)
              SettingsSection(
                backgroundColor: tileColor,
                children: [
                  Obx(
                    () => SettingsTile(
                      onTap: () async {
                        // Android exposes no API to revoke the exemption — the system
                        // prompt only ever grants it. To turn optimizations back on the
                        // user has to do it themselves, so send them to app settings and
                        // pick the status back up on resume.
                        if (optimizationsDisabled.value) {
                          await openAppSettings();
                          return;
                        }

                        final optsDisabled = await disableBatteryOptimizations();
                        await _refreshBatteryOptimizationStatus();
                        if (!optsDisabled) {
                          showSnackbar(
                            "Error",
                            "Battery optimizations were not disabled. Please try again.",
                            type: SnackbarType.error,
                          );
                        }
                      },
                      leading: SettingsLeadingIcon(
                        iosIcon: CupertinoIcons.battery_25,
                        materialIcon: Icons.battery_5_bar,
                        containerColor: optimizationsDisabled.value ? Colors.green : Colors.redAccent,
                      ),
                      title: "Battery Optimizations",
                      isThreeLine: true,
                      subtitle: optimizationsDisabled.value
                          ? "Disabled — the OS lets BlueBubbles run in the background. Tap to open system settings if you want to turn optimizations back on."
                          : "Enabled — the OS may stop BlueBubbles in the background. Tap to allow it to keep running. This may not do anything on some devices.",
                      trailing: !optimizationsDisabled.value
                          ? const NextButton()
                          : Icon(Icons.check, color: context.theme.colorScheme.outline),
                    ),
                  ),
                ],
              ),
            SettingsHeader(iosSubtitle: iosSubtitle, materialSubtitle: materialSubtitle, text: "Troubleshooting"),
            SettingsSection(
              backgroundColor: tileColor,
              children: [
                SettingsTile(
                  onTap: _runServerV2Migrations,
                  leading: const SettingsLeadingIcon(
                    iosIcon: CupertinoIcons.arrow_2_circlepath,
                    materialIcon: Icons.sync_alt,
                    containerColor: Colors.blueAccent,
                  ),
                  title: "Run v2 Server Migrations",
                  subtitle: "Refetch data that servers before v2 didn't send, like emoji tapbacks.",
                ),
                const SettingsDivider(padding: EdgeInsets.only(left: 16.0)),
                SettingsTile(
                  onTap: () => NavigationSvc.pushSettings(context, const SoftDeletedChatsPanel()),
                  leading: const SettingsLeadingIcon(
                    iosIcon: CupertinoIcons.trash_slash,
                    materialIcon: Icons.restore_from_trash,
                    containerColor: Colors.orangeAccent,
                  ),
                  title: "View Soft-Deleted Chats",
                  subtitle: "Shows only soft-deleted chats. Allows restoring them back to the main chat list.",
                  trailing: const NextButton(),
                ),
                const SettingsDivider(padding: EdgeInsets.only(left: 16.0)),
                SettingsTile(
                  onTap: () async {
                    NavigationSvc.pushSettings(
                      context,
                      ChatSelectorView(
                        onSelect: (Chat chat) async {
                          final bool? confirmed = await showBBDialog<bool>(
                            context: context,
                            title: "Delete Chat?",
                            body:
                                "This will permanently delete the chat, all of its messages, and all of its participants (handles). This cannot be undone.",
                            actions: [
                              BBDialogAction(
                                text: "Cancel",
                                onPressed: () => Navigator.of(context, rootNavigator: true).pop(false),
                              ),
                              BBDialogAction(
                                text: "Delete",
                                isDestructive: true,
                                color: Colors.redAccent,
                                onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
                              ),
                            ],
                          );

                          if (confirmed != true) return;

                          try {
                            await ChatsSvc.deleteChat(chat, deleteHandles: true);
                            showSnackbar(
                              "Chat Deleted",
                              "Successfully deleted chat and all associated data.",
                              type: SnackbarType.success,
                            );
                          } catch (ex, stacktrace) {
                            Logger.error("Failed to delete chat!", error: ex, trace: stacktrace);
                            showSnackbar(
                              "Failed to Delete Chat",
                              "Failed to delete chat: ${ex.toString()}",
                              type: SnackbarType.error,
                            );
                          }
                        },
                      ),
                    );
                  },
                  leading: const SettingsLeadingIcon(
                    iosIcon: CupertinoIcons.chat_bubble_2,
                    materialIcon: Icons.delete_forever,
                    containerColor: Colors.redAccent,
                  ),
                  title: "Delete a Chat",
                  subtitle:
                      "Permanently deletes a selected chat, all its messages, and all its participants. Use this to simulate a brand-new chat arrival.",
                ),
                const SettingsDivider(padding: EdgeInsets.only(left: 16.0)),
                SettingsTile(
                  onTap: () async {
                    final bool? confirmed = await showBBDialog<bool>(
                      context: context,
                      title: "Delete All Messaging Data?",
                      body:
                          "This will permanently delete ALL messages, attachments, chats, "
                          "participants (handles), and contacts from this device. This includes "
                          "attachment files, custom chat avatars/backgrounds, contact avatars, "
                          "and message caches. Your settings and themes will not be affected. "
                          "This cannot be undone.",
                      bodyTextAlign: TextAlign.center,
                      actions: [
                        BBDialogAction(
                          text: "Cancel",
                          onPressed: () => Navigator.of(context, rootNavigator: true).pop(false),
                        ),
                        BBDialogAction(
                          text: "Delete All",
                          isDestructive: true,
                          color: Colors.redAccent,
                          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
                        ),
                      ],
                    );

                    if (confirmed != true) return;

                    try {
                      await ChatsSvc.deleteAllMessagingData();
                      showSnackbar(
                        "Messaging Data Deleted",
                        "Successfully deleted all messages, chats, attachments, participants, and contacts.",
                        type: SnackbarType.success,
                      );
                    } catch (ex, stacktrace) {
                      Logger.error("Failed to delete all messaging data!", error: ex, trace: stacktrace);
                      showSnackbar(
                        "Failed to Delete Messaging Data",
                        "Failed to delete messaging data: ${ex.toString()}",
                        type: SnackbarType.error,
                      );
                      return;
                    }

                    if (!context.mounted) return;
                    await showAreYouSure(
                      context,
                      title: "Sync Messages Now?",
                      content: const Text(
                        "Would you like to sync messages from the server now? You can also do this later.",
                      ),
                      noText: "Not Now",
                      yesText: "Sync Now",
                      onNo: () => Navigator.of(context, rootNavigator: true).pop(),
                      onYes: () async {
                        Navigator.of(context, rootNavigator: true).pop();
                        if (!context.mounted) return;
                        final range = await showSyncTimeRangeDialog(context);
                        if (range == null) return;

                        // Same mechanism as "Manually Sync Messages" on the Server
                        // Management page: a single global message query bounded by
                        // start/end, which discovers and creates any chats referenced
                        // by the synced messages.
                        final mgr = IncrementalSyncManager(
                          startTimestamp: range.start.millisecondsSinceEpoch,
                          endTimestamp: range.end.millisecondsSinceEpoch,
                        );
                        if (!context.mounted) return;
                        showDialog(
                          context: context,
                          builder: (context) => SyncDialog(manager: mgr),
                        );
                        await mgr.start();
                      },
                    );
                  },
                  leading: const SettingsLeadingIcon(
                    iosIcon: CupertinoIcons.trash,
                    materialIcon: Icons.delete_forever,
                    containerColor: Colors.redAccent,
                  ),
                  title: "Delete All Messaging Data",
                  subtitle:
                      "Permanently deletes ALL messages, chats, attachments, participants, and contacts on this device.",
                ),
              ],
            ),
            SettingsHeader(iosSubtitle: iosSubtitle, materialSubtitle: materialSubtitle, text: "Subscription"),
            SettingsSection(
              backgroundColor: tileColor,
              children: [
                Obx(
                  () => SettingsSwitch(
                    onChanged: (bool val) => SubscriptionSvc.debugDisabled.value = val,
                    initialVal: SubscriptionSvc.debugDisabled.value,
                    title: "Disable Subscription Features",
                    subtitle:
                        "Acts as if your server had no subscription, to see how games, stickers and Genmoji "
                        "look without one. Turns off again when the app restarts.",
                    isThreeLine: true,
                    backgroundColor: tileColor,
                    leading: const SettingsLeadingIcon(
                      iosIcon: CupertinoIcons.lock,
                      materialIcon: Icons.lock_outline,
                      containerColor: Colors.orange,
                    ),
                  ),
                ),
              ],
            ),
            SettingsHeader(iosSubtitle: iosSubtitle, materialSubtitle: materialSubtitle, text: "Audit"),
            SettingsSection(
              backgroundColor: tileColor,
              children: [
                SettingsTile(
                  onTap: () => NavigationSvc.pushSettings(context, const HandleAuditPanel()),
                  leading: const SettingsLeadingIcon(
                    iosIcon: CupertinoIcons.person_crop_circle_badge_exclam,
                    materialIcon: Icons.person_search,
                    containerColor: Colors.deepPurpleAccent,
                  ),
                  title: "Audit Handles",
                  subtitle:
                      "Scans local handles for a missing originalROWID (the server-side ID used to link "
                      "messages to their sender) and lets you try to repair the affected ones.",
                  trailing: const NextButton(),
                ),
              ],
            ),
            SettingsHeader(iosSubtitle: iosSubtitle, materialSubtitle: materialSubtitle, text: "Memory"),
            SettingsSection(
              backgroundColor: tileColor,
              children: [
                SettingsTile(
                  onTap: () => NavigationSvc.pushSettings(context, const CacheTuningPanel()),
                  leading: const SettingsLeadingIcon(
                    iosIcon: CupertinoIcons.memories,
                    materialIcon: Icons.memory,
                    containerColor: Colors.teal,
                  ),
                  title: "Cache Tuning",
                  subtitle: !Capabilities.isMobileOs
                      ? "Purge caches by hand and watch what each purge frees."
                      : "Choose how much the app releases when it goes to the background, purge caches by hand, "
                            "and watch what each purge frees.",
                  trailing: const NextButton(),
                ),
              ],
            ),
            SettingsHeader(iosSubtitle: iosSubtitle, materialSubtitle: materialSubtitle, text: "Storage"),
            Obx(() {
              final DatabaseStorageEngine engine = activeStorageEngine.value;
              final bool isObjectBox = engine == DatabaseStorageEngine.objectbox;
              final List<DatabaseStorageEngine> targets = Capabilities.hasLocalFileSystem
                  ? StorageMigrationService.migrationTargetsFrom(engine)
                  : const <DatabaseStorageEngine>[];
              final bool showLegacyBackup =
                  !isObjectBox && Capabilities.hasLocalFileSystem && hasLegacyBackup.value;
              final String sizeLabel = _formatBackupSize(legacyBackupSizeBytes.value);

              return SettingsSection(
                backgroundColor: tileColor,
                children: [
                  SettingsTile(
                    leading: SettingsLeadingIcon(
                      iosIcon: CupertinoIcons.layers_alt,
                      materialIcon: Icons.storage_rounded,
                      containerColor: isObjectBox ? Colors.orange : Colors.green,
                    ),
                    title: "Database Engine",
                    subtitle: engine.displayName,
                  ),
                  for (final target in targets) ...[
                    const SettingsDivider(padding: EdgeInsets.only(left: 16.0)),
                    SettingsTile(
                      onTap: () => _openDatabaseSwitch(target),
                      leading: SettingsLeadingIcon(
                        iosIcon: target == DatabaseStorageEngine.drift
                            ? CupertinoIcons.arrow_up_circle_fill
                            : CupertinoIcons.arrow_2_circlepath_circle_fill,
                        materialIcon: target == DatabaseStorageEngine.drift
                            ? Icons.upgrade_rounded
                            : Icons.swap_horiz_rounded,
                        containerColor: target == DatabaseStorageEngine.drift ? Colors.blueAccent : Colors.deepOrange,
                      ),
                      title: "Migrate & Switch to ${target.displayName}",
                      subtitle:
                          "Migrate your current ${engine.displayName} data to ${target.displayName} and switch "
                          "live to compare performance. Your current database stays safely backed up.",
                      isThreeLine: true,
                      trailing: const NextButton(),
                    ),
                  ],
                  if (showLegacyBackup) ...[
                    const SettingsDivider(padding: EdgeInsets.only(left: 16.0)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SettingsTile(
                          onTap: deletingLegacyBackup.value ? null : _deleteLegacyBackup,
                          leading: const SettingsLeadingIcon(
                            iosIcon: CupertinoIcons.archivebox_fill,
                            materialIcon: Icons.storage,
                            containerColor: Colors.orangeAccent,
                          ),
                          title: "Legacy ObjectBox Backup ($sizeLabel)",
                          subtitle:
                              "Pre-migration database backup (objectbox.bak) kept after upgrading to SQLite. "
                              "Safe to delete once your messages look right.",
                          isThreeLine: true,
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 16, right: 16, bottom: 12),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: OutlinedButton.icon(
                              onPressed: deletingLegacyBackup.value ? null : _deleteLegacyBackup,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.theme.colorScheme.error,
                                side: BorderSide(color: context.theme.colorScheme.error.withValues(alpha: 0.5)),
                              ),
                              icon: deletingLegacyBackup.value
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.delete_outline, size: 18),
                              label: Text(deletingLegacyBackup.value ? "Deleting..." : "Delete Legacy Backup"),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              );
            }),
            if (Capabilities.isDesktopOs) const SizedBox(height: 100),
          ]),
        ),
      ],
    );
  }
}
