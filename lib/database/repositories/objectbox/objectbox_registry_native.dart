import 'dart:io';

import 'package:bluebubbles/database/io/attachment.dart' as obx_io;
import 'package:bluebubbles/database/io/chat.dart' as obx_io;
import 'package:bluebubbles/database/io/contact_v2.dart' as obx_io;
import 'package:bluebubbles/database/io/custom_group.dart' as obx_io;
import 'package:bluebubbles/database/io/fcm_data.dart' as obx_io;
import 'package:bluebubbles/database/io/handle.dart' as obx_io;
import 'package:bluebubbles/database/io/message.dart' as obx_io;
import 'package:bluebubbles/database/io/theme.dart' as obx_io;
import 'package:bluebubbles/database/io/theme_entry.dart' as obx_io;
import 'package:bluebubbles/database/io/theme_object.dart' as obx_io;
import 'package:bluebubbles/database/repositories/interfaces/attachment_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/chat_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/contact_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/custom_group_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/fcm_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/handle_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/message_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/stats_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/theme_repository.dart';
import 'package:bluebubbles/database/repositories/interfaces/transaction_runner.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_attachment_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_chat_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_contact_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_custom_group_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_fcm_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_handle_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_message_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_stats_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_theme_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_transaction_runner.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;
import 'package:bluebubbles/services/execution/task_runner.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;

/// Opens or attaches to the native ObjectBox [obx.Store] at `<appDocPath>/objectbox`
/// (or [directoryOverride] when supplied, e.g. in tests).
///
/// If a store is already open in this process (such as when a background isolate
/// like `GlobalIsolate` or `IncrementalSyncIsolate` initializes), attaches directly
/// to the existing store via [obx.Store.attach].
Future<Object> openObjectBoxStore({required String appDocPath, String? directoryOverride}) async {
  final dir = directoryOverride ?? p.join(appDocPath, 'objectbox');
  await Directory(dir).create(recursive: true);

  if (obx.Store.isOpen(dir)) {
    Logger.info('Attaching to existing ObjectBox store ($dir)...', tag: 'Database');
    return obx.Store.attach(obx.getObjectBoxModel(), dir);
  }

  try {
    Logger.info('Opening ObjectBox store ($dir)...', tag: 'Database');
    return await obx.openStore(directory: dir);
  } catch (e) {
    if (e.toString().contains('another store is still open using the same path')) {
      Logger.info('Retrying attach to existing ObjectBox store ($dir)...', tag: 'Database');
      return obx.Store.attach(obx.getObjectBoxModel(), dir);
    }
    rethrow;
  }
}

/// Registers all 9 ObjectBox repository adapters, [DatabaseTransactionRunner],
/// and [TaskRunner] in GetIt.
///
/// Safe to call again after a database reset/switch — replaces prior singletons cleanly.
void registerObjectBoxRepositories(Object store, {TaskRunner? taskRunner}) {
  final obxStore = store as obx.Store;
  final gi = GetIt.I;

  void registerOrReplace<T extends Object>(T instance) {
    if (gi.isRegistered<T>()) {
      gi.unregister<T>();
    }
    gi.registerSingleton<T>(instance);
  }

  registerOrReplace<DatabaseTransactionRunner>(ObjectBoxTransactionRunner(obxStore));
  registerOrReplace<ChatRepository>(ObjectBoxChatRepository(obxStore));
  registerOrReplace<MessageRepository>(ObjectBoxMessageRepository(obxStore));
  registerOrReplace<AttachmentRepository>(ObjectBoxAttachmentRepository(obxStore));
  registerOrReplace<HandleRepository>(ObjectBoxHandleRepository(obxStore));
  registerOrReplace<ContactRepository>(ObjectBoxContactRepository(obxStore));
  registerOrReplace<CustomGroupRepository>(ObjectBoxCustomGroupRepository(obxStore));
  registerOrReplace<ThemeRepository>(ObjectBoxThemeRepository(obxStore));
  registerOrReplace<FcmRepository>(ObjectBoxFcmRepository(obxStore));
  registerOrReplace<StatsRepository>(ObjectBoxStatsRepository(obxStore));

  final runner = taskRunner ?? (gi.isRegistered<TaskRunner>() ? gi<TaskRunner>() : createPlatformTaskRunner());
  // Ensure no stale DriftIsolate port lingers when ObjectBox is active.
  runner.driftIsolateConnectPort = null;
  registerOrReplace<TaskRunner>(runner);
}

/// Unregisters all ObjectBox repositories and [DatabaseTransactionRunner] from GetIt,
/// optionally closing [store] when [closeStore] is `true`.
Future<void> unregisterObjectBoxRepositories({Object? store, bool closeStore = false}) async {
  final gi = GetIt.I;
  for (final fn in <void Function()>[
    () => gi.isRegistered<StatsRepository>() ? gi.unregister<StatsRepository>() : null,
    () => gi.isRegistered<FcmRepository>() ? gi.unregister<FcmRepository>() : null,
    () => gi.isRegistered<ThemeRepository>() ? gi.unregister<ThemeRepository>() : null,
    () => gi.isRegistered<CustomGroupRepository>() ? gi.unregister<CustomGroupRepository>() : null,
    () => gi.isRegistered<ContactRepository>() ? gi.unregister<ContactRepository>() : null,
    () => gi.isRegistered<HandleRepository>() ? gi.unregister<HandleRepository>() : null,
    () => gi.isRegistered<AttachmentRepository>() ? gi.unregister<AttachmentRepository>() : null,
    () => gi.isRegistered<MessageRepository>() ? gi.unregister<MessageRepository>() : null,
    () => gi.isRegistered<ChatRepository>() ? gi.unregister<ChatRepository>() : null,
    () => gi.isRegistered<DatabaseTransactionRunner>() ? gi.unregister<DatabaseTransactionRunner>() : null,
  ]) {
    fn();
  }
  if (closeStore && store != null) {
    await closeObjectBoxStore(store);
  }
}

/// Wipes messaging-scoped ObjectBox boxes (chats, messages, attachments, handles,
/// contacts, custom groups) while preserving themes and FCM configuration.
Future<void> resetObjectBoxMessagingData(Object store) async {
  final obxStore = store as obx.Store;
  obxStore.runInTransaction(obx.TxMode.write, () {
    obxStore.box<obx_io.Attachment>().removeAll();
    obxStore.box<obx_io.Message>().removeAll();
    obxStore.box<obx_io.Chat>().removeAll();
    obxStore.box<obx_io.Handle>().removeAll();
    obxStore.box<obx_io.ContactV2>().removeAll();
    obxStore.box<obx_io.CustomGroup>().removeAll();
  });
}

/// Wipes every ObjectBox box, including themes and FCM configuration (full app reset).
Future<void> resetObjectBoxAll(Object store) async {
  final obxStore = store as obx.Store;
  obxStore.runInTransaction(obx.TxMode.write, () {
    obxStore.box<obx_io.Attachment>().removeAll();
    obxStore.box<obx_io.Message>().removeAll();
    obxStore.box<obx_io.Chat>().removeAll();
    obxStore.box<obx_io.Handle>().removeAll();
    obxStore.box<obx_io.ContactV2>().removeAll();
    obxStore.box<obx_io.CustomGroup>().removeAll();
    obxStore.box<obx_io.ThemeStruct>().removeAll();
    obxStore.box<obx_io.ThemeEntry>().removeAll();
    // ignore: deprecated_member_use_from_same_package
    obxStore.box<obx_io.ThemeObject>().removeAll();
    obxStore.box<obx_io.FCMData>().removeAll();
  });
}

/// Closes [store] if it is not already closed.
Future<void> closeObjectBoxStore(Object store) async {
  final obxStore = store as obx.Store;
  if (!obxStore.isClosed()) {
    obxStore.close();
  }
}
