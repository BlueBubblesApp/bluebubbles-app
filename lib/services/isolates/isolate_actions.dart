import 'package:bluebubbles/services/backend/actions/app_actions.dart';
import 'package:bluebubbles/services/backend/actions/chat_actions.dart';
import 'package:bluebubbles/services/backend/actions/contact_v2_actions.dart';
import 'package:bluebubbles/services/backend/actions/image_actions.dart';
import 'package:bluebubbles/services/backend/actions/log_actions.dart';
import 'package:bluebubbles/services/backend/actions/prefs_actions.dart';
import 'package:bluebubbles/services/backend/actions/send_message_actions.dart';
import 'package:bluebubbles/services/backend/actions/server_actions.dart';
import 'package:bluebubbles/services/backend/actions/storage_actions.dart';
import 'package:bluebubbles/services/backend/actions/sync_actions.dart';
import 'package:bluebubbles/services/backend/actions/test_actions.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/network/http_service.dart';

class IsolateActons {
  static final Map<IsolateRequestType, IsolateAction> actions = {
    // Testing — sync and/or fixed-type params, so wrap as async lambdas.
    // NOTE: Sync functions and no-arg functions MUST be wrapped as async lambdas
    // because IsolateAction = Future<dynamic> Function(dynamic).
    // Async Future<void>/Future<T> functions can be referenced directly.
    IsolateRequestType.testReturnInput: (data) async => TestActions.executeTestReturnInput(data as String),
    IsolateRequestType.testPrintInput: (data) async {
      TestActions.executeTestPrintInput(data as String);
    },
    IsolateRequestType.testThrowError: (data) async {
      TestActions.executeTestThrowError(data as String);
    },

    // App
    IsolateRequestType.checkForUpdate: (data) => AppActions.checkForUpdate(data as Map<String, dynamic>? ?? {}),

    // Server — no-arg, wrap to accept and ignore the data param
    IsolateRequestType.checkForServerUpdate: (_) => ServerActions.checkForServerUpdate(),
    IsolateRequestType.getServerDetails: (_) => ServerActions.getServerDetails(),

    // Image — sync image conversions wrapped as async lambdas
    IsolateRequestType.convertImageToPng: (data) async => ImageActions.convertToPng(data as Map<String, dynamic>),
    IsolateRequestType.convertIcoToPng: (data) async => ImageActions.convertIcoToPng(data as Map<String, dynamic>),
    IsolateRequestType.readExifData: ImageActions.readExifData,
    IsolateRequestType.getGifDimensions: ImageActions.getGifDimensions,
    IsolateRequestType.readExifOrientation: ImageActions.readExifOrientation,
    IsolateRequestType.generatePreview: (data) async => ImageActions.generatePreview(data as Map<String, dynamic>),

    // Prefs
    IsolateRequestType.saveReplyToMessageState: PrefsActions.saveReplyToMessageState,
    IsolateRequestType.loadReplyToMessageState: PrefsActions.loadReplyToMessageState,
    IsolateRequestType.clearAllReplyToMessageStates: PrefsActions.clearAllReplyToMessageStates,
    IsolateRequestType.syncAllSettings: PrefsActions.syncAllSettings,
    IsolateRequestType.syncSettings: PrefsActions.syncSettings,

    // Chat (heavy/background-safe pipelines)
    IsolateRequestType.clearNotificationForChat: ChatActions.clearNotificationForChat,
    IsolateRequestType.bulkSyncChats: ChatActions.bulkSyncChats,

    // ContactV2 (heavy contact matching, avatars, and server uploads)
    IsolateRequestType.syncContactsToHandles: ContactV2Actions.syncContactsToHandles,
    IsolateRequestType.syncContactsToHandlesWithStats: ContactV2Actions.syncContactsToHandlesWithStats,
    IsolateRequestType.getContactAvatar: ContactV2Actions.getContactAvatar,
    IsolateRequestType.uploadContactsV2: ContactV2Actions.uploadContacts,
    IsolateRequestType.getAccountContactCounts: ContactV2Actions.getAccountContactCounts,

    // Network
    IsolateRequestType.setOriginOverride: (data) async {
      HttpSvc.originOverride = data as String?;
    },

    // Sync
    IsolateRequestType.performIncrementalSync: SyncActions.performIncrementalSync,
    IsolateRequestType.bulkSyncData: SyncActions.bulkSyncData,

    // Log actions
    IsolateRequestType.getLogs: (data) => LogActions.getLogs(data as Map<String, dynamic>),

    // Send message (routed through isolate so sends survive backgrounding)
    IsolateRequestType.sendTextMessage: SendMessageActions.sendTextMessage,
    IsolateRequestType.sendTapback: SendMessageActions.sendTapback,
    IsolateRequestType.sendMultipartMessage: SendMessageActions.sendMultipartMessage,
    IsolateRequestType.sendAttachmentMessage: SendMessageActions.sendAttachmentMessage,
    IsolateRequestType.sendMultiAttachmentMessage: SendMessageActions.sendMultiAttachmentMessage,
    IsolateRequestType.sendAppMessage: SendMessageActions.sendAppMessage,

    // Storage analyzer
    IsolateRequestType.analyzeStorage: (data) async => StorageActions.analyze(data as Map<String, dynamic>),
    IsolateRequestType.deleteStorageAttachments: (data) async =>
        StorageActions.deleteAttachments(data as Map<String, dynamic>),
  };
}
