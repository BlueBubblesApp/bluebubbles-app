import 'package:bluebubbles/helpers/backend/startup_tasks.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/network/network_tasks.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:get/get.dart';

SetupService setup = Get.isRegistered<SetupService>() ? Get.find<SetupService>() : Get.put(SetupService());

class SetupService extends GetxService {
  Future<void>? _setupInFlight;

  Future<void> startSetup(
    int numberOfMessagesPerPage,
    bool skipEmptyChats,
    bool saveToDownloads,
    bool syncGroupChatIcons,
    int? syncTimeFilter,
  ) {
    if (_setupInFlight != null) return _setupInFlight!;

    final future = _runSetup(
      numberOfMessagesPerPage,
      skipEmptyChats,
      saveToDownloads,
      syncGroupChatIcons,
      syncTimeFilter,
    );
    _setupInFlight = future;
    return future.whenComplete(() {
      if (identical(_setupInFlight, future)) {
        _setupInFlight = null;
      }
    });
  }

  Future<void> _runSetup(
    int numberOfMessagesPerPage,
    bool skipEmptyChats,
    bool saveToDownloads,
    bool syncGroupChatIcons,
    int? syncTimeFilter,
  ) async {
    SyncSvc.numberOfMessagesPerPage = numberOfMessagesPerPage;
    SyncSvc.skipEmptyChats = skipEmptyChats;
    SyncSvc.saveToDownloads = saveToDownloads;
    SyncSvc.syncGroupChatIcons = syncGroupChatIcons;
    SyncSvc.syncTimeFilter = syncTimeFilter;

    SyncSvc.initFullSync();

    // Pre-fetch server details before the full sync so sync managers can
    // read SettingsSvc.serverDetails.value synchronously during the sync.
    await SettingsSvc.fetchServerDetails();
    await SyncSvc.startFullSync();
    // Do not mark setup finished if the sync was stopped or failed mid-way.
    if (SyncSvc.fullSyncManager?.status.value != SyncStatus.COMPLETED_SUCCESS) {
      return;
    }
    await _finishSetup();
  }

  Future<void> _finishSetup() async {
    SettingsSvc.settings.finishedSetup.value = true;
    await SettingsSvc.settings.saveOneAsync('finishedSetup');
    StartupTasks.startFreshResyncOnly = false;
    await PrefsSvc.database.setStartFreshResyncOnly(false);
    await StartupTasks.onStartup();
    await NetworkTasks.onConnect();
  }
}
