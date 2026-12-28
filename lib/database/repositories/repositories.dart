import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/repositories/attachment_repository.dart';
import 'package:bluebubbles/database/repositories/chat_repository.dart';
import 'package:bluebubbles/database/repositories/contact_repository.dart';
import 'package:bluebubbles/database/repositories/custom_group_repository.dart';
import 'package:bluebubbles/database/repositories/fcm_repository.dart';
import 'package:bluebubbles/database/repositories/handle_repository.dart';
import 'package:bluebubbles/database/repositories/message_repository.dart';
import 'package:bluebubbles/database/repositories/stats_repository.dart';
import 'package:bluebubbles/database/repositories/theme_repository.dart';
import 'package:bluebubbles/services/execution/task_runner.dart';
import 'package:get_it/get_it.dart';

export 'package:bluebubbles/database/drift/app_database.dart';
export 'package:bluebubbles/database/repositories/attachment_repository.dart';
export 'package:bluebubbles/database/repositories/chat_repository.dart';
export 'package:bluebubbles/database/repositories/contact_repository.dart';
export 'package:bluebubbles/database/repositories/custom_group_repository.dart';
export 'package:bluebubbles/database/repositories/fcm_repository.dart';
export 'package:bluebubbles/database/repositories/handle_repository.dart';
export 'package:bluebubbles/database/repositories/message_repository.dart';
export 'package:bluebubbles/database/repositories/stats_repository.dart';
export 'package:bluebubbles/database/repositories/theme_repository.dart';

// ignore_for_file: non_constant_identifier_names

AppDatabase get AppDb => GetIt.I<AppDatabase>();
ChatRepository get ChatRepo => GetIt.I<ChatRepository>();
MessageRepository get MessageRepo => GetIt.I<MessageRepository>();
AttachmentRepository get AttachmentRepo => GetIt.I<AttachmentRepository>();
HandleRepository get HandleRepo => GetIt.I<HandleRepository>();
ContactRepository get ContactRepo => GetIt.I<ContactRepository>();
CustomGroupRepository get CustomGroupRepo => GetIt.I<CustomGroupRepository>();
ThemeRepository get ThemeRepo => GetIt.I<ThemeRepository>();
FcmRepository get FcmRepo => GetIt.I<FcmRepository>();
StatsRepository get StatsRepo => GetIt.I<StatsRepository>();
TaskRunner get TaskRunnerSvc => GetIt.I<TaskRunner>();

/// Registers [AppDatabase], all 9 Drift repositories, and [TaskRunner] in GetIt.
/// Safe to call again after a database reset/migration — replaces prior singletons cleanly.
void registerDriftRepositories(AppDatabase db, {TaskRunner? taskRunner}) {
  final gi = GetIt.I;

  void registerOrReplace<T extends Object>(T instance) {
    if (gi.isRegistered<T>()) {
      gi.unregister<T>();
    }
    gi.registerSingleton<T>(instance);
  }

  registerOrReplace<AppDatabase>(db);
  registerOrReplace<ChatRepository>(ChatRepository(db));
  registerOrReplace<MessageRepository>(MessageRepository(db));
  registerOrReplace<AttachmentRepository>(AttachmentRepository(db));
  registerOrReplace<HandleRepository>(HandleRepository(db));
  registerOrReplace<ContactRepository>(ContactRepository(db));
  registerOrReplace<CustomGroupRepository>(CustomGroupRepository(db));
  registerOrReplace<ThemeRepository>(ThemeRepository(db));
  registerOrReplace<FcmRepository>(FcmRepository(db));
  registerOrReplace<StatsRepository>(StatsRepository(db));

  final runner = taskRunner ?? (gi.isRegistered<TaskRunner>() ? gi<TaskRunner>() : createPlatformTaskRunner());
  if (db.connectionInfo?.isolateConnectPort != null) {
    runner.driftIsolateConnectPort = db.connectionInfo!.isolateConnectPort;
  }
  registerOrReplace<TaskRunner>(runner);
}

/// Unregisters all Drift repositories and [AppDatabase] from GetIt.
Future<void> unregisterDriftRepositories({bool closeDb = false}) async {
  final gi = GetIt.I;
  if (closeDb && gi.isRegistered<AppDatabase>()) {
    await gi<AppDatabase>().close();
  }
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
    () => gi.isRegistered<AppDatabase>() ? gi.unregister<AppDatabase>() : null,
  ]) {
    fn();
  }
}
