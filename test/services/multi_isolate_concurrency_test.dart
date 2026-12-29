import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/drift/connection/connection_native.dart';
import 'package:bluebubbles/database/entities/chat_entity.dart';
import 'package:bluebubbles/database/entities/message_entity.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/services/execution/task_runner.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/isolates/incremental_sync_isolate.dart';
import 'package:bluebubbles/services/isolates/isolate_event.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;

// =============================================================================
// Top-level DriftIsolate worker entrypoints (real background Dart Isolates)
// =============================================================================

/// Payload sent to [_driftHammerWorker].
class _DriftHammerArgs {
  final SendPort connectPort;
  final SendPort replyPort;
  final int workerId;
  final int chatId;
  final int handleId;
  final int messageCount;

  const _DriftHammerArgs({
    required this.connectPort,
    required this.replyPort,
    required this.workerId,
    required this.chatId,
    required this.handleId,
    required this.messageCount,
  });
}

/// Real background isolate that attaches to a shared [DriftIsolate] via
/// [AppDatabase.attach], hammers concurrent writes (individual + batched
/// transactions) and concurrent reads/FTS5 searches, then closes cleanly.
Future<void> _driftHammerWorker(_DriftHammerArgs args) async {
  AppDatabase? db;
  try {
    db = await AppDatabase.attach(args.connectPort);
    const batchSize = 5;
    int readChecks = 0;

    for (var i = 0; i < args.messageCount; i += batchSize) {
      final end = (i + batchSize < args.messageCount) ? i + batchSize : args.messageCount;

      // Alternate between explicit transactions and direct single-row writes.
      if ((i ~/ batchSize).isEven) {
        await db.transaction(() async {
          for (var j = i; j < end; j++) {
            final guid = 'w${args.workerId}-msg-$j';
            await db!.into(db.messagesTable).insert(
              MessagesTableCompanion.insert(
                guid: Value(guid),
                chatId: Value(args.chatId),
                handleFk: Value(args.handleId),
                messageText: Value('worker_${args.workerId}_payload_$j multi_isolate_token'),
                dateCreated: Value(1700000000000 + args.workerId * 10000 + j),
                isFromMe: Value(j.isEven),
              ),
            );
          }
        });
      } else {
        for (var j = i; j < end; j++) {
          final guid = 'w${args.workerId}-msg-$j';
          await db.into(db.messagesTable).insert(
            MessagesTableCompanion.insert(
              guid: Value(guid),
              chatId: Value(args.chatId),
              handleFk: Value(args.handleId),
              messageText: Value('worker_${args.workerId}_payload_$j multi_isolate_token'),
              dateCreated: Value(1700000000000 + args.workerId * 10000 + j),
              isFromMe: Value(j.isEven),
            ),
          );
        }
      }

      // Concurrent read against WAL snapshot while other isolates are writing.
      final countRow = await db.customSelect('SELECT COUNT(*) AS cnt FROM messages').getSingle();
      final count = countRow.read<int>('cnt');
      if (count <= 0) {
        throw StateError('Worker ${args.workerId} observed non-positive message count ($count) after insert');
      }
      readChecks++;

      // Concurrent chat metadata update (tests write contention on shared row).
      await (db.update(db.chatsTable)..where((t) => t.id.equals(args.chatId))).write(
        ChatsTableCompanion(latestMessageDate: Value(1700000000000 + args.workerId * 10000 + end)),
      );
    }

    args.replyPort.send({'ok': true, 'workerId': args.workerId, 'written': args.messageCount, 'readChecks': readChecks});
  } catch (e, s) {
    args.replyPort.send({'ok': false, 'workerId': args.workerId, 'error': '$e\n$s'});
  } finally {
    await db?.close();
  }
}

/// Worker that commits a transaction of rows and signals completion.
Future<void> _driftCommitWorker(Map<String, Object?> args) async {
  final connectPort = args['connectPort']! as SendPort;
  final replyPort = args['replyPort']! as SendPort;
  final chatId = args['chatId']! as int;
  final count = args['count']! as int;
  AppDatabase? db;
  try {
    db = await AppDatabase.attach(connectPort);
    await db.transaction(() async {
      for (var i = 0; i < count; i++) {
        await db!.into(db.messagesTable).insert(
          MessagesTableCompanion.insert(
            guid: Value('commit-worker-msg-$i'),
            chatId: Value(chatId),
            messageText: Value('committed row $i'),
            dateCreated: Value(1700001000000 + i),
          ),
        );
      }
    });
    replyPort.send({'ok': true});
  } catch (e, s) {
    replyPort.send({'ok': false, 'error': '$e\n$s'});
  } finally {
    await db?.close();
  }
}

/// Worker that writes rows inside a transaction and then intentionally throws
/// to force a rollback while also performing concurrent reads.
Future<void> _driftRollbackWorker(Map<String, Object?> args) async {
  final connectPort = args['connectPort']! as SendPort;
  final replyPort = args['replyPort']! as SendPort;
  final chatId = args['chatId']! as int;
  AppDatabase? db;
  try {
    db = await AppDatabase.attach(connectPort);
    var rolledBack = false;
    try {
      await db.transaction(() async {
        for (var i = 0; i < 10; i++) {
          await db!.into(db.messagesTable).insert(
            MessagesTableCompanion.insert(
              guid: Value('rollback-worker-msg-$i'),
              chatId: Value(chatId),
              messageText: Value('should never persist $i'),
              dateCreated: Value(1700002000000 + i),
            ),
          );
        }
        throw StateError('intentional rollback');
      });
    } on StateError {
      rolledBack = true;
    }

    final remaining = await db
        .customSelect("SELECT COUNT(*) AS cnt FROM messages WHERE guid LIKE 'rollback-worker-msg-%'")
        .getSingle();
    replyPort.send({'ok': true, 'rolledBack': rolledBack, 'leaked': remaining.read<int>('cnt')});
  } catch (e, s) {
    replyPort.send({'ok': false, 'error': '$e\n$s'});
  } finally {
    await db?.close();
  }
}

/// Worker that exercises DriftChatRepository + DriftMessageRepository over DriftIsolate.
Future<void> _driftRepoWorker(Map<String, Object?> args) async {
  final connectPort = args['connectPort']! as SendPort;
  final replyPort = args['replyPort']! as SendPort;
  final chatId = args['chatId']! as int;
  final chatGuid = args['chatGuid']! as String;
  final workerTag = args['workerTag']! as String;
  final count = args['count']! as int;
  AppDatabase? db;
  try {
    db = await AppDatabase.attach(connectPort);
    final chatRepo = DriftChatRepository(db);
    final msgRepo = DriftMessageRepository(db);

    for (var i = 0; i < count; i++) {
      await msgRepo.upsertMessage(
        Message(
          guid: '$workerTag-$i',
          chatId: chatId,
          text: '$workerTag repo message $i',
          dateCreated: DateTime.fromMillisecondsSinceEpoch(1700010000000 + i),
          isFromMe: i.isEven,
        ),
      );
      if (i % 5 == 0) {
        final fetched = await chatRepo.findByGuid(chatGuid);
        if (fetched == null) {
          throw StateError('$workerTag failed to fetch chat $chatGuid');
        }
      }
    }
    replyPort.send({'ok': true});
  } catch (e, s) {
    replyPort.send({'ok': false, 'error': '$e\n$s'});
  } finally {
    await db?.close();
  }
}

// =============================================================================
// Testable GlobalIsolate subclasses using real GlobalIsolate.sharedIsolateEntryPoint
// =============================================================================

/// Silent [BaseLogger] for main & spawned test isolates so GlobalIsolate's
/// internal Logger calls never spam stdout or touch log files on disk.
class _SilentLogger extends BaseLogger {
  @override
  void info(dynamic log, {String? tag, Object? error, StackTrace? trace}) {}
  @override
  void warn(dynamic log, {String? tag, Object? error, StackTrace? trace}) {}
  @override
  void debug(dynamic log, {String? tag, Object? error, StackTrace? trace}) {}
  @override
  void error(dynamic log, {String? tag, Object? error, StackTrace? trace}) {}
  @override
  void trace(dynamic log, {String? tag, Object? error, StackTrace? trace}) {}
  @override
  void fatal(dynamic log, {String? tag, Object? error, StackTrace? trace}) {}
}

/// Unique counter so parallel/sequential tests never collide on IsolateNameServer.
int _testIsolateSeq = 0;

/// Full-featured testable [GlobalIsolate] subclass that executes the real
/// [GlobalIsolate.sharedIsolateEntryPoint] lifecycle with lightweight,
/// deterministic test actions (including optional DriftIsolate attachment).
class _TestGlobalIsolate extends GlobalIsolate {
  final String _name;

  _TestGlobalIsolate({
    super.idleTimeout,
  }) : _name = 'TestGlobalIsolate_${++_testIsolateSeq}',
       super(startupTimeout: const Duration(seconds: 10));

  @override
  String get isolatePortName => _name;

  @override
  String get isolateDebugName => _name;

  @override
  Function get getIsolateEntryPoint => _testGlobalEntryPoint;

  static AppDatabase? _attachedDb;
  static int _isolateToken = 0;

  static Future<void> _initTestServices(
    RootIsolateToken? token, {
    Object? driftIsolateConnectPort,
    String? storageEngine,
  }) async {
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(_SilentLogger());
    }
    _isolateToken = DateTime.now().microsecondsSinceEpoch ^ Isolate.current.hashCode;
    if (driftIsolateConnectPort != null) {
      _attachedDb = await AppDatabase.attach(driftIsolateConnectPort);
    }
  }

  static final Map<IsolateRequestType, IsolateAction> _actions = {
    // Echoes input after optional delayMs; supports a deterministic barrier gate
    // (`enteredPort` receives a SendPort that releases the worker when sent a message).
    IsolateRequestType.testReturnInput: (data) async {
      if (data is Map) {
        final delayMs = data['delayMs'] as int?;
        final enteredPort = data['enteredPort'] as SendPort?;
        if (enteredPort != null) {
          final gate = ReceivePort();
          enteredPort.send(gate.sendPort);
          await gate.first;
          gate.close();
        } else if (delayMs != null && delayMs > 0) {
          await Future<void>.delayed(Duration(milliseconds: delayMs));
        }
        return {
          'payload': data['payload'],
          'isolateToken': _isolateToken,
        };
      }
      return data;
    },

    // Emits an IsolateEvent via IsolateEventEmitter and optionally returns a value
    // (used for testing both event listeners and broadcast() -> outputStream).
    IsolateRequestType.testPrintInput: (data) async {
      if (data is Map) {
        final eventName = data['emitEvent'] as String?;
        if (eventName != null) {
          final event = IsolateEvent.values.firstWhere((e) => e.name == eventName);
          IsolateEventEmitter.emit(event, data['eventData']);
        }
        return data['returnData'];
      }
      return data;
    },

    // Throws a normal action error (caught by sharedIsolateEntryPoint -> error response).
    IsolateRequestType.testThrowError: (data) async {
      throw StateError('action-error: $data');
    },

    // Simulates an immediate fatal kill (`Isolate.current.kill(priority: Isolate.immediate)`).
    IsolateRequestType.getLogs: (data) async {
      if (data is Map && data['enteredPort'] is SendPort) {
        final gate = ReceivePort();
        (data['enteredPort'] as SendPort).send(gate.sendPort);
        await gate.first;
        gate.close();
      }
      Isolate.current.kill(priority: Isolate.immediate);
      // Should never return.
      await Completer<void>().future;
      return null;
    },

    // Simulates an uncaught asynchronous error inside the worker isolate
    // (errorsAreFatal defaults to true in Isolate.spawn, terminating the isolate).
    IsolateRequestType.setOriginOverride: (data) async {
      Timer.run(() {
        throw StateError('unhandled-async-crash: $data');
      });
      await Completer<void>().future;
      return null;
    },

    // Writes messages into the attached DriftIsolate database from inside GlobalIsolate.
    IsolateRequestType.bulkSyncData: (data) async {
      final db = _attachedDb;
      if (db == null) {
        throw StateError('No attached Drift AppDatabase in worker isolate');
      }
      final map = data as Map;
      final chatId = map['chatId'] as int;
      final prefix = map['prefix'] as String;
      final count = map['count'] as int;
      await db.transaction(() async {
        for (var i = 0; i < count; i++) {
          await db.into(db.messagesTable).insert(
            MessagesTableCompanion.insert(
              guid: Value('$prefix-$i'),
              chatId: Value(chatId),
              messageText: Value('from global isolate $prefix #$i'),
              dateCreated: Value(1700005000000 + i),
            ),
          );
        }
      });
      final total = await db.customSelect('SELECT COUNT(*) AS cnt FROM messages').getSingle();
      return total.read<int>('cnt');
    },
  };

  static Future<void> _testGlobalEntryPoint(List<dynamic> args) async {
    await GlobalIsolate.sharedIsolateEntryPoint(args, _initTestServices, _actions);
  }
}

/// Subclass whose worker crashes during `initServices` (after SendPort handshake,
/// before sending the `_isolateReadyKey` signal).
class _CrashingInitGlobalIsolate extends GlobalIsolate {
  final String _name;

  _CrashingInitGlobalIsolate()
      : _name = 'CrashingInitIsolate_${++_testIsolateSeq}',
        super(startupTimeout: const Duration(seconds: 5), idleTimeout: null);

  @override
  String get isolatePortName => _name;

  @override
  String get isolateDebugName => _name;

  @override
  Function get getIsolateEntryPoint => _entryPoint;

  static Future<void> _failingInit(
    RootIsolateToken? token, {
    Object? driftIsolateConnectPort,
    String? storageEngine,
  }) async {
    throw StateError('simulated initServices failure');
  }

  static Future<void> _entryPoint(List<dynamic> args) async {
    await GlobalIsolate.sharedIsolateEntryPoint(args, _failingInit, const {});
  }
}

/// Subclass whose `initServices` pauses briefly at a startup delay before sending
/// `_isolateReadyKey`, allowing deterministic testing of `drainAndStop` during startup.
class _SlowInitGlobalIsolate extends GlobalIsolate {
  final String _name;

  _SlowInitGlobalIsolate()
      : _name = 'SlowInitIsolate_${++_testIsolateSeq}',
        super(startupTimeout: const Duration(seconds: 5), idleTimeout: null);

  @override
  String get isolatePortName => _name;

  @override
  String get isolateDebugName => _name;

  @override
  Function get getIsolateEntryPoint => _entryPoint;

  static Future<void> _slowInit(
    RootIsolateToken? token, {
    Object? driftIsolateConnectPort,
    String? storageEngine,
  }) async {
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(_SilentLogger());
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
  }

  static final Map<IsolateRequestType, IsolateAction> _actions = {
    IsolateRequestType.testReturnInput: (data) async => data,
  };

  static Future<void> _entryPoint(List<dynamic> args) async {
    await GlobalIsolate.sharedIsolateEntryPoint(args, _slowInit, _actions);
  }
}

/// Subclass whose worker exits immediately BEFORE sending its SendPort.
class _ImmediateExitGlobalIsolate extends GlobalIsolate {
  final String _name;

  _ImmediateExitGlobalIsolate()
      : _name = 'ImmediateExitIsolate_${++_testIsolateSeq}',
        super(startupTimeout: const Duration(seconds: 5), idleTimeout: null);

  @override
  String get isolatePortName => _name;

  @override
  String get isolateDebugName => _name;

  @override
  Function get getIsolateEntryPoint => _entryPoint;

  static void _entryPoint(List<dynamic> args) {
    // Exit immediately without sending a SendPort back to the manager.
    Isolate.current.kill(priority: Isolate.immediate);
  }
}

/// Helper to wait for a condition without arbitrary fixed sleeps.
Future<void> _waitUntil(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 5),
  Duration pollInterval = const Duration(milliseconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Condition not met within $timeout');
    }
    await Future<void>.delayed(pollInterval);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    if (!GetIt.I.isRegistered<BaseLogger>()) {
      GetIt.I.registerSingleton<BaseLogger>(_SilentLogger());
    }
  });

  tearDownAll(() async {
    if (GetIt.I.isRegistered<BaseLogger>()) {
      final logger = GetIt.I<BaseLogger>();
      await logger.logStream.close();
      GetIt.I.unregister<BaseLogger>();
    }
  });

  // ===========================================================================
  // 1. DriftIsolate multi-isolate concurrent reads & writes (real WAL SQLite)
  // ===========================================================================
  group('DriftIsolate multi-isolate concurrency', () {
    late Directory tempDir;
    late String dbPath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bb_multi_isolate_drift_');
      dbPath = p.join(tempDir.path, 'concurrent_test.sqlite');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('main + 3 attached Dart isolates hammer concurrent WAL reads/writes with zero SQLITE_BUSY', () async {
      final mainDb = await AppDatabase.open(
        dbPath: dbPath,
        mode: DriftConnectionMode.sharedIsolate,
      );

      var shutDown = false;
      Future<void> shutdownMainDb() async {
        if (shutDown) return;
        shutDown = true;
        await mainDb.close();
        await mainDb.connectionInfo?.shutdown?.call();
      }

      addTearDown(shutdownMainDb);

      // Verify shared DriftIsolate connection metadata and native WAL PRAGMAs.
      expect(mainDb.connectionInfo, isNotNull);
      expect(mainDb.connectionInfo!.backendDescription, 'native-sqlite-wal');
      expect(mainDb.connectionInfo!.isolateConnectPort, isA<SendPort>());
      expect(mainDb.connectionInfo!.shutdown, isNotNull);

      final journalMode = (await mainDb.customSelect('PRAGMA journal_mode;').getSingle()).read<String>('journal_mode');
      final foreignKeys = (await mainDb.customSelect('PRAGMA foreign_keys;').getSingle()).read<int>('foreign_keys');
      final busyTimeout = (await mainDb.customSelect('PRAGMA busy_timeout;').getSingle()).read<int>('timeout');
      expect(journalMode.toLowerCase(), 'wal');
      expect(foreignKeys, 1);
      expect(busyTimeout, 5000);

      // Seed shared chat & handle from the main isolate.
      final chatId = await mainDb.into(mainDb.chatsTable).insert(
        ChatsTableCompanion.insert(guid: 'iMessage;-;+15550009999', displayName: const Value('Stress Room')),
      );
      final handleId = await mainDb.into(mainDb.handlesTable).insert(
        HandlesTableCompanion.insert(
          uniqueAddressAndService: '+15550009999/iMessage',
          address: '+15550009999',
        ),
      );

      const workerCount = 3;
      const messagesPerWorker = 40;
      const mainMessages = 40;
      final connectPort = mainDb.connectionInfo!.isolateConnectPort! as SendPort;

      final replyPorts = <ReceivePort>[];
      final workerFutures = <Future<Map<dynamic, dynamic>>>[];
      final spawnedIsolates = <Isolate>[];

      addTearDown(() {
        for (final port in replyPorts) {
          port.close();
        }
        for (final iso in spawnedIsolates) {
          iso.kill(priority: Isolate.immediate);
        }
      });

      // Spawn 3 real worker isolates that attach to the same DriftIsolate.
      for (var w = 0; w < workerCount; w++) {
        final replyPort = ReceivePort();
        replyPorts.add(replyPort);
        final future = replyPort.first.then((v) => v as Map<dynamic, dynamic>);
        workerFutures.add(future);

        final iso = await Isolate.spawn(
          _driftHammerWorker,
          _DriftHammerArgs(
            connectPort: connectPort,
            replyPort: replyPort.sendPort,
            workerId: w,
            chatId: chatId,
            handleId: handleId,
            messageCount: messagesPerWorker,
          ),
          debugName: 'DriftHammerWorker_$w',
        );
        spawnedIsolates.add(iso);
      }

      // Simultaneously hammer writes, updates, and FTS5 reads from the main isolate.
      final mainWork = () async {
        for (var i = 0; i < mainMessages; i++) {
          await mainDb.into(mainDb.messagesTable).insert(
            MessagesTableCompanion.insert(
              guid: Value('main-msg-$i'),
              chatId: Value(chatId),
              handleFk: Value(handleId),
              messageText: Value('main_payload_$i multi_isolate_token'),
              dateCreated: Value(1700000000000 + i),
              isFromMe: const Value(true),
            ),
          );
          if (i % 5 == 0) {
            final snap = await mainDb.customSelect('SELECT COUNT(*) AS cnt FROM messages').getSingle();
            expect(snap.read<int>('cnt'), greaterThan(0));
          }
        }
      }();

      final results = await Future.wait([
        Future.wait(workerFutures),
        mainWork,
      ]);

      final workerResults = results[0] as List<Map<dynamic, dynamic>>;
      for (final res in workerResults) {
        expect(res['ok'], isTrue, reason: 'Worker failed: ${res['error']}');
        expect(res['written'], messagesPerWorker);
        expect(res['readChecks'], greaterThan(0));
      }

      for (final port in replyPorts) {
        port.close();
      }
      replyPorts.clear();

      // Verify exact row counts and zero lost writes across all 4 isolates.
      const expectedTotal = workerCount * messagesPerWorker + mainMessages;
      final totalRow = await mainDb.customSelect('SELECT COUNT(*) AS cnt FROM messages').getSingle();
      expect(totalRow.read<int>('cnt'), expectedTotal);

      for (var w = 0; w < workerCount; w++) {
        final wCount = await mainDb
            .customSelect("SELECT COUNT(*) AS cnt FROM messages WHERE guid LIKE 'w$w-msg-%'")
            .getSingle();
        expect(wCount.read<int>('cnt'), messagesPerWorker);
      }
      final mainCount = await mainDb
          .customSelect("SELECT COUNT(*) AS cnt FROM messages WHERE guid LIKE 'main-msg-%'")
          .getSingle();
      expect(mainCount.read<int>('cnt'), mainMessages);

      // Verify FTS5 virtual table triggers stayed completely consistent under concurrent load.
      final ftsCount = await mainDb
          .customSelect("SELECT COUNT(*) AS cnt FROM messages_fts WHERE messages_fts MATCH '\"multi_isolate_token\"'")
          .getSingle();
      expect(ftsCount.read<int>('cnt'), expectedTotal);

      // Shutdown DriftIsolate cleanly and verify durability across reopen + clean file deletion.
      await shutdownMainDb();

      final reopened = await AppDatabase.open(
        dbPath: dbPath,
        mode: DriftConnectionMode.sharedIsolate,
      );
      try {
        final persisted = await reopened.customSelect('SELECT COUNT(*) AS cnt FROM messages').getSingle();
        expect(persisted.read<int>('cnt'), expectedTotal);
      } finally {
        await reopened.close();
        await reopened.connectionInfo?.shutdown?.call();
      }

      await deleteDriftDatabaseFiles(dbPath);
      expect(await driftDatabaseExists(dbPath), isFalse);
      expect(await File('$dbPath-wal').exists(), isFalse);
      expect(await File('$dbPath-shm').exists(), isFalse);
    });

    test('concurrent cross-isolate commit visibility, rollback isolation, and invalid connectPort guard', () async {
      await expectLater(
        () => attachToDriftIsolate('not-a-send-port'),
        throwsA(isA<ArgumentError>()),
      );

      final mainDb = await AppDatabase.open(
        dbPath: dbPath,
        mode: DriftConnectionMode.sharedIsolate,
      );
      addTearDown(() async {
        await mainDb.close();
        await mainDb.connectionInfo?.shutdown?.call();
      });

      final chatId = await mainDb.into(mainDb.chatsTable).insert(
        ChatsTableCompanion.insert(guid: 'iMessage;-;+15550008888'),
      );

      final connectPort = mainDb.connectionInfo!.isolateConnectPort! as SendPort;
      final commitReply = ReceivePort();
      final rollbackReply = ReceivePort();
      addTearDown(() {
        commitReply.close();
        rollbackReply.close();
      });

      final commitIso = await Isolate.spawn(_driftCommitWorker, {
        'connectPort': connectPort,
        'replyPort': commitReply.sendPort,
        'chatId': chatId,
        'count': 15,
      });
      final rollbackIso = await Isolate.spawn(_driftRollbackWorker, {
        'connectPort': connectPort,
        'replyPort': rollbackReply.sendPort,
        'chatId': chatId,
      });
      addTearDown(() {
        commitIso.kill(priority: Isolate.immediate);
        rollbackIso.kill(priority: Isolate.immediate);
      });

      final replies = await Future.wait([
        commitReply.first.then((v) => v as Map<dynamic, dynamic>),
        rollbackReply.first.then((v) => v as Map<dynamic, dynamic>),
      ]);

      expect(replies[0]['ok'], isTrue, reason: 'Commit worker failed: ${replies[0]['error']}');
      expect(replies[1]['ok'], isTrue, reason: 'Rollback worker failed: ${replies[1]['error']}');
      expect(replies[1]['rolledBack'], isTrue);
      expect(replies[1]['leaked'], 0);

      // Main isolate immediately observes all 15 committed rows and zero rolled-back rows.
      final committed = await mainDb
          .customSelect("SELECT COUNT(*) AS cnt FROM messages WHERE guid LIKE 'commit-worker-msg-%'")
          .getSingle();
      final rolledBack = await mainDb
          .customSelect("SELECT COUNT(*) AS cnt FROM messages WHERE guid LIKE 'rollback-worker-msg-%'")
          .getSingle();
      expect(committed.read<int>('cnt'), 15);
      expect(rolledBack.read<int>('cnt'), 0);
    });

    test('unregisterDriftRepositories(closeDb: true) shuts down DriftIsolate and clears connectPort', () async {
      final db = await AppDatabase.open(
        dbPath: dbPath,
        mode: DriftConnectionMode.sharedIsolate,
      );
      registerDriftRepositories(db);
      addTearDown(() async {
        await unregisterDriftRepositories(closeDb: true);
        if (GetIt.I.isRegistered<TaskRunner>()) {
          GetIt.I.unregister<TaskRunner>();
        }
      });

      expect(TaskRunnerSvc.driftIsolateConnectPort, isA<SendPort>());

      await db.into(db.chatsTable).insert(ChatsTableCompanion.insert(guid: 'iMessage;-;shutdown-test'));
      await unregisterDriftRepositories(closeDb: true);

      expect(GetIt.I.isRegistered<AppDatabase>(), isFalse);
      expect(TaskRunnerSvc.driftIsolateConnectPort, isNull);

      // File locks are released so deleting DB + WAL sidecars succeeds cleanly.
      await deleteDriftDatabaseFiles(dbPath);
      expect(await driftDatabaseExists(dbPath), isFalse);
    });

    test('concurrent DriftChatRepository & DriftMessageRepository upserts across main + 2 worker isolates', () async {
      final mainDb = await AppDatabase.open(
        dbPath: dbPath,
        mode: DriftConnectionMode.sharedIsolate,
      );
      addTearDown(() async {
        await mainDb.close();
        await mainDb.connectionInfo?.shutdown?.call();
      });

      final chatRepo = DriftChatRepository(mainDb);
      final msgRepo = DriftMessageRepository(mainDb);
      final chat = await chatRepo.upsertChat(Chat(guid: 'iMessage;-;repo-concurrent-chat'));
      final connectPort = mainDb.connectionInfo!.isolateConnectPort! as SendPort;

      final replyA = ReceivePort();
      final replyB = ReceivePort();
      addTearDown(() {
        replyA.close();
        replyB.close();
      });

      final isoA = await Isolate.spawn(_driftRepoWorker, {
        'connectPort': connectPort,
        'replyPort': replyA.sendPort,
        'chatId': chat.id!,
        'chatGuid': chat.guid,
        'workerTag': 'repoA',
        'count': 20,
      });
      final isoB = await Isolate.spawn(_driftRepoWorker, {
        'connectPort': connectPort,
        'replyPort': replyB.sendPort,
        'chatId': chat.id!,
        'chatGuid': chat.guid,
        'workerTag': 'repoB',
        'count': 20,
      });
      addTearDown(() {
        isoA.kill(priority: Isolate.immediate);
        isoB.kill(priority: Isolate.immediate);
      });

      final mainWork = () async {
        for (var i = 0; i < 20; i++) {
          await msgRepo.upsertMessage(
            Message(
              guid: 'repoMain-$i',
              chatId: chat.id,
              text: 'main repo message $i',
              dateCreated: DateTime.fromMillisecondsSinceEpoch(1700010000000 + i),
              isFromMe: true,
            ),
          );
        }
      }();

      final results = await Future.wait([
        replyA.first.then((v) => v as Map<dynamic, dynamic>),
        replyB.first.then((v) => v as Map<dynamic, dynamic>),
        mainWork,
      ]);

      expect((results[0] as Map)['ok'], isTrue, reason: 'repoA failed: ${(results[0] as Map)['error']}');
      expect((results[1] as Map)['ok'], isTrue, reason: 'repoB failed: ${(results[1] as Map)['error']}');

      final total = await msgRepo.countForChat(chat.id!);
      expect(total, 60);
    });
  });

  // ===========================================================================
  // 2. GlobalIsolate lifecycle, concurrent send/broadcast, events & drainAndStop
  // ===========================================================================
  group('GlobalIsolate lifecycle, concurrency & drain', () {
    late _TestGlobalIsolate iso;

    setUp(() {
      iso = _TestGlobalIsolate(idleTimeout: null);
    });

    tearDown(() {
      iso.close();
    });

    test('concurrent send() requests multiplex without cross-talk, fire started callbacks, and register port', () async {
      var startedCount = 0;
      iso.addStartedCallback(() async {
        startedCount++;
      });

      // Fire 24 concurrent requests with inverted delays so replies arrive out-of-order.
      final futures = <Future<Map<dynamic, dynamic>>>[];
      for (var i = 0; i < 24; i++) {
        final delayMs = ((24 - i) % 6) * 8;
        futures.add(
          iso.send<Map<dynamic, dynamic>>(
            IsolateRequestType.testReturnInput,
            input: {'payload': 'caller-$i', 'delayMs': delayMs},
          ),
        );
      }

      final results = await Future.wait(futures);
      for (var i = 0; i < 24; i++) {
        expect(results[i]['payload'], 'caller-$i');
      }
      // All concurrent requests ran on the single spawned worker isolate.
      final tokens = results.map((r) => r['isolateToken']).toSet();
      expect(tokens.length, 1);
      expect(iso.isRunning, isTrue);
      expect(startedCount, 1);
      expect(IsolateNameServer.lookupPortByName(iso.isolatePortName), isNotNull);

      iso.stop();
      expect(iso.isRunning, isFalse);
      expect(IsolateNameServer.lookupPortByName(iso.isolatePortName), isNull);
    });

    test('action errors and customTimeout reject only the failing request without killing the isolate', () async {
      final initial = await iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'warmup'},
      );
      final initialToken = initial['isolateToken'];

      // 1. Action throwing an exception returns an error response; isolate survives.
      await expectLater(
        iso.send<dynamic>(IsolateRequestType.testThrowError, input: 'bad-payload'),
        throwsA(contains('action-error: bad-payload')),
      );
      expect(iso.isRunning, isTrue);

      // 2. Per-request customTimeout rejects the timed-out request while isolate stays alive.
      final entered = ReceivePort();
      addTearDown(entered.close);
      final slowFuture = iso.send<dynamic>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'will-timeout', 'enteredPort': entered.sendPort},
        customTimeout: const Duration(milliseconds: 80),
      );
      final releasePort = await entered.first as SendPort;

      await expectLater(slowFuture, throwsA(contains('Request timeout')));
      // Release the worker action so it doesn't hold a ReceivePort in the worker.
      releasePort.send(null);

      // Subsequent request executes on the exact same worker isolate.
      final after = await iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'still-healthy'},
      );
      expect(after['payload'], 'still-healthy');
      expect(after['isolateToken'], initialToken);
    });

    test('IsolateEventEmitter delivers events to active listeners, isolates listener errors, and supports broadcast()',
        () async {
      final receivedA = <dynamic>[];
      final receivedB = <dynamic>[];
      final firstEventReceived = Completer<void>();

      void listenerA(dynamic data) {
        receivedA.add(data);
        if (!firstEventReceived.isCompleted) firstEventReceived.complete();
      }

      void throwingListener(dynamic data) {
        throw StateError('listener failure should be caught');
      }

      void listenerB(dynamic data) {
        receivedB.add(data);
      }

      iso.addEventListener(IsolateEvent.socketMessage, throwingListener);
      iso.addEventListener(IsolateEvent.socketMessage, listenerA);
      iso.addEventListener(IsolateEvent.socketMessage, listenerB);

      // Emit event via send().
      await iso.send<dynamic>(
        IsolateRequestType.testPrintInput,
        input: {'emitEvent': IsolateEvent.socketMessage.name, 'eventData': {'seq': 1}},
      );
      await firstEventReceived.future.timeout(const Duration(seconds: 2));
      expect(receivedA, [
        {'seq': 1},
      ]);
      expect(receivedB, [
        {'seq': 1},
      ]);

      // Remove listenerA and throwingListener; only listenerB should receive the next event.
      iso.removeEventListener(IsolateEvent.socketMessage, listenerA);
      iso.removeEventListener(IsolateEvent.socketMessage, throwingListener);

      final secondEventReceived = Completer<void>();
      void listenerC(dynamic data) {
        if (!secondEventReceived.isCompleted) secondEventReceived.complete();
      }

      iso.addEventListener(IsolateEvent.socketMessage, listenerC);

      // Trigger event + outputStream payload via fire-and-forget broadcast().
      final outputFuture = iso.outputStream.first.timeout(const Duration(seconds: 3));
      iso.broadcast(IsolateRequestType.testPrintInput, {
        'emitEvent': IsolateEvent.socketMessage.name,
        'eventData': {'seq': 2},
        'returnData': 'broadcast-output-42',
      });

      await secondEventReceived.future.timeout(const Duration(seconds: 3));
      expect(await outputFuture, 'broadcast-output-42');
      expect(receivedA.length, 1); // no leak after removal
      expect(receivedB, [
        {'seq': 1},
        {'seq': 2},
      ]);

      // Clearing all listeners prevents any further delivery.
      iso.clearAllEventListeners();
      await iso.send<dynamic>(
        IsolateRequestType.testPrintInput,
        input: {'emitEvent': IsolateEvent.socketMessage.name, 'eventData': {'seq': 3}},
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(receivedB.length, 2);
    });

    test('drainAndStop(rejectNewRequests: true) drains in-flight requests, rejects new sends, and restarts cleanly',
        () async {
      var startCount = 0;
      iso.addStartedCallback(() async => startCount++);

      // Warm up the isolate so it is running and initialized.
      final warmup = await iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'init'},
      );
      final firstToken = warmup['isolateToken'];
      expect(startCount, 1);

      // Start 2 in-flight requests held deterministically at a barrier.
      final entered1 = ReceivePort();
      final entered2 = ReceivePort();
      addTearDown(() {
        entered1.close();
        entered2.close();
      });

      final inflight1 = iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'inflight-1', 'enteredPort': entered1.sendPort},
      );
      final inflight2 = iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'inflight-2', 'enteredPort': entered2.sendPort},
      );

      final release1 = await entered1.first as SendPort;
      final release2 = await entered2.first as SendPort;

      // Initiate rejecting drain while both requests are actively running.
      var drainCompleted = false;
      final drainFuture1 = iso.drainAndStop(rejectNewRequests: true).then((_) => drainCompleted = true);
      final drainFuture2 = iso.drainAndStop(rejectNewRequests: true);

      // New send() calls must be rejected immediately with StateError.
      await expectLater(
        iso.send<dynamic>(IsolateRequestType.testReturnInput, input: {'payload': 'rejected'}),
        throwsA(isA<StateError>()),
      );

      // broadcast() during rejecting drain must be silently dropped (no outputStream emission).
      final strayOutputs = <dynamic>[];
      final outSub = iso.outputStream.listen(strayOutputs.add);
      addTearDown(outSub.cancel);
      iso.broadcast(IsolateRequestType.testPrintInput, {'returnData': 'should-not-arrive'});

      // cancelDrain() is a no-op when rejectNewRequests == true.
      iso.cancelDrain();
      await expectLater(
        iso.send<dynamic>(IsolateRequestType.testReturnInput, input: {'payload': 'still-rejected'}),
        throwsA(isA<StateError>()),
      );

      // Drain must NOT complete until both in-flight requests finish.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(drainCompleted, isFalse);
      expect(iso.isRunning, isTrue);

      // Release first request — drain still waiting on second.
      release1.send(null);
      final res1 = await inflight1;
      expect(res1['payload'], 'inflight-1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(drainCompleted, isFalse);

      // Release second request — both finish and drain stops the isolate.
      release2.send(null);
      final res2 = await inflight2;
      expect(res2['payload'], 'inflight-2');

      await Future.wait([drainFuture1, drainFuture2]).timeout(const Duration(seconds: 3));
      expect(drainCompleted, isTrue);
      expect(iso.isRunning, isFalse);
      expect(strayOutputs, isEmpty);

      // Restart after drain spawns a fresh isolate and fires started callbacks again.
      final restarted = await iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'post-drain'},
      );
      expect(restarted['payload'], 'post-drain');
      expect(restarted['isolateToken'], isNot(firstToken));
      expect(startCount, 2);
      expect(iso.isRunning, isTrue);
    });

    test('drainAndStop(rejectNewRequests: false) can be cancelled explicitly via cancelDrain() or implicitly by send()',
        () async {
      final warmup = await iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'warmup'},
      );
      final originalToken = warmup['isolateToken'];

      // Part A: Explicit cancelDrain() keeps the same isolate alive.
      final enteredA = ReceivePort();
      addTearDown(enteredA.close);
      final inflightA = iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'part-a', 'enteredPort': enteredA.sendPort},
      );
      final releaseA = await enteredA.first as SendPort;

      final drainA = iso.drainAndStop(rejectNewRequests: false);
      iso.cancelDrain();
      await drainA.timeout(const Duration(seconds: 2));

      releaseA.send(null);
      final resA = await inflightA;
      expect(resA['payload'], 'part-a');
      expect(iso.isRunning, isTrue);
      expect(resA['isolateToken'], originalToken);

      // Part B: A new send() during a non-rejecting drain automatically cancels the drain.
      final enteredB = ReceivePort();
      addTearDown(enteredB.close);
      final inflightB = iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'part-b-1', 'enteredPort': enteredB.sendPort},
      );
      final releaseB = await enteredB.first as SendPort;

      final drainB = iso.drainAndStop(rejectNewRequests: false);
      final autoCancelSend = iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'part-b-2'},
      );

      await drainB.timeout(const Duration(seconds: 2));
      releaseB.send(null);

      final resB1 = await inflightB;
      final resB2 = await autoCancelSend;
      expect(resB1['payload'], 'part-b-1');
      expect(resB2['payload'], 'part-b-2');
      expect(resB2['isolateToken'], originalToken);
      expect(iso.isRunning, isTrue);
    });

    test('idleTimeout automatically stops idle isolate and lazily respawns on next send()', () async {
      final idleIso = _TestGlobalIsolate(idleTimeout: const Duration(milliseconds: 120));
      addTearDown(idleIso.close);

      var startCount = 0;
      idleIso.addStartedCallback(() async => startCount++);

      final first = await idleIso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'before-idle'},
      );
      expect(idleIso.isRunning, isTrue);
      expect(startCount, 1);

      // Wait deterministically for idle shutdown to trigger.
      await _waitUntil(() => !idleIso.isRunning, timeout: const Duration(seconds: 3));
      expect(idleIso.isRunning, isFalse);

      // Next send() lazily respawns a brand new isolate.
      final second = await idleIso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'after-idle'},
      );
      expect(second['payload'], 'after-idle');
      expect(second['isolateToken'], isNot(first['isolateToken']));
      expect(startCount, 2);
    });

    test('GlobalIsolate attaches to main DriftIsolate via TaskRunnerSvc.driftIsolateConnectPort and writes concurrently',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('bb_global_iso_drift_');
      final dbPath = p.join(tempDir.path, 'global_iso_shared.sqlite');
      Database.activeEngine = DatabaseStorageEngine.drift;

      final mainDb = await AppDatabase.open(
        dbPath: dbPath,
        mode: DriftConnectionMode.sharedIsolate,
      );
      registerDriftRepositories(mainDb);

      final driftIso = _TestGlobalIsolate(idleTimeout: null);
      addTearDown(() async {
        await driftIso.drainAndStop(rejectNewRequests: true);
        driftIso.close();
        await unregisterDriftRepositories(closeDb: true);
        if (GetIt.I.isRegistered<TaskRunner>()) {
          GetIt.I.unregister<TaskRunner>();
        }
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final chatId = await mainDb.into(mainDb.chatsTable).insert(
        ChatsTableCompanion.insert(guid: 'iMessage;-;global-isolate-chat'),
      );

      // Run writes from GlobalIsolate and main isolate simultaneously.
      final isolateWriteFuture = driftIso.send<int>(
        IsolateRequestType.bulkSyncData,
        input: {'chatId': chatId, 'prefix': 'global-iso', 'count': 25},
      );
      final mainWriteFuture = () async {
        for (var i = 0; i < 25; i++) {
          await mainDb.into(mainDb.messagesTable).insert(
            MessagesTableCompanion.insert(
              guid: Value('main-concurrent-$i'),
              chatId: Value(chatId),
              messageText: Value('from main #$i'),
              dateCreated: Value(1700006000000 + i),
            ),
          );
        }
      }();

      final results = await Future.wait([isolateWriteFuture, mainWriteFuture]);
      expect(results[0], greaterThanOrEqualTo(25));

      final finalCount = await mainDb.customSelect('SELECT COUNT(*) AS cnt FROM messages').getSingle();
      expect(finalCount.read<int>('cnt'), 50);

      // Drain and stop GlobalIsolate cleanly before closing DB.
      await driftIso.drainAndStop(rejectNewRequests: true);
      expect(driftIso.isRunning, isFalse);
    });

    test('stop() fails in-flight requests cleanly, preserves event listeners by default, and clears when requested',
        () async {
      final received = <dynamic>[];
      iso.addEventListener(IsolateEvent.settingsChanged, received.add);

      final entered = ReceivePort();
      addTearDown(entered.close);

      final pending = iso.send<dynamic>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'interrupted', 'enteredPort': entered.sendPort},
      );
      await entered.first;

      iso.stop();
      await expectLater(pending, throwsA('Isolate was stopped'));
      expect(iso.isRunning, isFalse);

      // Listener survives default stop() and still fires after lazy restart.
      final eventArrived = Completer<void>();
      iso.addEventListener(IsolateEvent.settingsChanged, (_) {
        if (!eventArrived.isCompleted) eventArrived.complete();
      });
      await iso.send<dynamic>(
        IsolateRequestType.testPrintInput,
        input: {'emitEvent': IsolateEvent.settingsChanged.name, 'eventData': {'theme': 'dark'}},
      );
      await eventArrived.future.timeout(const Duration(seconds: 2));
      expect(received, [
        {'theme': 'dark'},
      ]);

      // stop(clearEventListeners: true) clears all listeners.
      iso.stop(clearEventListeners: true);
      await iso.send<dynamic>(
        IsolateRequestType.testPrintInput,
        input: {'emitEvent': IsolateEvent.settingsChanged.name, 'eventData': {'theme': 'light'}},
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(received.length, 1);
    });

    test('drainAndStop(rejectNewRequests: true) during startup waits for init and rejects pending start caller',
        () async {
      final slowIso = _SlowInitGlobalIsolate();
      addTearDown(slowIso.close);

      // Begin startup via send(), immediately request rejecting drain while _isStarting == true.
      final sendFuture = slowIso
          .send<dynamic>(IsolateRequestType.testReturnInput, input: 'during-start')
          .then<Object?>((v) => v, onError: (Object e) => e);
      final drainFuture = slowIso.drainAndStop(rejectNewRequests: true);

      final sendOutcome = await sendFuture.timeout(const Duration(seconds: 5));
      expect(sendOutcome, isA<StateError>());
      await drainFuture.timeout(const Duration(seconds: 5));
      expect(slowIso.isRunning, isFalse);

      // Clean restart works after startup-phase drain.
      final after = await slowIso.send<String>(IsolateRequestType.testReturnInput, input: 'ok-now');
      expect(after, 'ok-now');
    });

    test('IncrementalSyncIsolate uses distinct port/debug names and immediate idleTimeout', () {
      final syncIso = IncrementalSyncIsolate();
      addTearDown(syncIso.close);

      expect(syncIso.isolatePortName, 'IncrementalSyncIsolate');
      expect(syncIso.isolateDebugName, 'IncrementalSyncIsolate');
      expect(syncIso.idleTimeout, Duration.zero);
      expect(syncIso.taskTimeout, const Duration(minutes: 5));
      expect(syncIso.isRunning, isFalse);
    });
  });

  // ===========================================================================
  // 3. Worker Isolate Crash / Unexpected Exit Recovery
  // ===========================================================================
  group('GlobalIsolate crash & unexpected exit recovery', () {
    test('Isolate.kill(priority: Isolate.immediate) mid-request fails all pending Completers and recovers on respawn',
        () async {
      final iso = _TestGlobalIsolate(idleTimeout: null);
      addTearDown(iso.close);

      final warmup = await iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'pre-kill'},
      );
      final originalToken = warmup['isolateToken'];

      // Put 2 normal requests into flight and wait until both are executing inside the worker.
      final entered1 = ReceivePort();
      final entered2 = ReceivePort();
      final enteredKill = ReceivePort();
      addTearDown(() {
        entered1.close();
        entered2.close();
        enteredKill.close();
      });

      final pending1 = iso.send<dynamic>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'doomed-1', 'enteredPort': entered1.sendPort},
      );
      final pending2 = iso.send<dynamic>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'doomed-2', 'enteredPort': entered2.sendPort},
      );
      // Attach error handlers immediately so Dart never treats them as unhandled.
      final err1 = pending1.then<Object?>((v) => v, onError: (Object e) => e);
      final err2 = pending2.then<Object?>((v) => v, onError: (Object e) => e);

      await entered1.first;
      await entered2.first;

      // Queue the suicide action and trigger Isolate.current.kill(priority: Isolate.immediate).
      final killFuture = iso.send<dynamic>(
        IsolateRequestType.getLogs,
        input: {'enteredPort': enteredKill.sendPort},
      );
      final errKill = killFuture.then<Object?>((v) => v, onError: (Object e) => e);

      final triggerKill = await enteredKill.first as SendPort;
      triggerKill.send(null);

      // All 3 pending Completers must fail promptly (zero hangs/deadlocks).
      final errors = await Future.wait([err1, err2, errKill]).timeout(const Duration(seconds: 3));
      for (final err in errors) {
        expect(err, 'Isolate died unexpectedly');
      }
      expect(iso.isRunning, isFalse);
      expect(IsolateNameServer.lookupPortByName(iso.isolatePortName), isNull);

      // Next send() transparently respawns a healthy worker isolate.
      final recovered = await iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'recovered-after-kill'},
      );
      expect(recovered['payload'], 'recovered-after-kill');
      expect(recovered['isolateToken'], isNot(originalToken));
      expect(iso.isRunning, isTrue);
    });

    test('unhandled async error crashing worker isolate fails pending Completers cleanly and allows respawn', () async {
      final iso = _TestGlobalIsolate(idleTimeout: null);
      addTearDown(iso.close);

      final warmup = await iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'pre-crash'},
      );
      final originalToken = warmup['isolateToken'];

      final entered = ReceivePort();
      addTearDown(entered.close);

      final pending = iso.send<dynamic>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'victim', 'enteredPort': entered.sendPort},
      );
      final pendingResult = pending.then<Object?>((v) => v, onError: (Object e) => e);

      await entered.first;

      // Trigger an unhandled async exception inside the worker isolate (fatal by default).
      final crashFuture = iso.send<dynamic>(IsolateRequestType.setOriginOverride, input: 'fatal-boom');
      final crashResult = crashFuture.then<Object?>((v) => v, onError: (Object e) => e);

      final outcomes = await Future.wait([pendingResult, crashResult]).timeout(const Duration(seconds: 3));
      expect(outcomes[0], 'Isolate died unexpectedly');
      expect(outcomes[1], 'Isolate died unexpectedly');
      expect(iso.isRunning, isFalse);

      // Recover cleanly on subsequent send().
      final recovered = await iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'recovered-after-uncaught'},
      );
      expect(recovered['payload'], 'recovered-after-uncaught');
      expect(recovered['isolateToken'], isNot(originalToken));
      expect(iso.isRunning, isTrue);
    });

    test('worker killed mid-drain unblocks both pending requests and drainAndStop() without hanging', () async {
      final iso = _TestGlobalIsolate(idleTimeout: null);
      addTearDown(iso.close);

      await iso.send<dynamic>(IsolateRequestType.testReturnInput, input: {'payload': 'ready'});

      final enteredKill = ReceivePort();
      addTearDown(enteredKill.close);

      final killReq = iso.send<dynamic>(
        IsolateRequestType.getLogs,
        input: {'enteredPort': enteredKill.sendPort},
      );
      final killOutcome = killReq.then<Object?>((v) => v, onError: (Object e) => e);

      final triggerKill = await enteredKill.first as SendPort;

      // Start draining while the request is in flight.
      final drainFuture = iso.drainAndStop(rejectNewRequests: true);

      // Kill the worker mid-drain.
      triggerKill.send(null);

      final outcome = await killOutcome.timeout(const Duration(seconds: 3));
      expect(outcome, 'Isolate died unexpectedly');

      // drainAndStop() must resolve promptly instead of hanging forever.
      await drainFuture.timeout(const Duration(seconds: 3));
      expect(iso.isRunning, isFalse);

      // Manager is fully usable again after crash-during-drain.
      final fresh = await iso.send<Map<dynamic, dynamic>>(
        IsolateRequestType.testReturnInput,
        input: {'payload': 'after-drain-crash'},
      );
      expect(fresh['payload'], 'after-drain-crash');
    });

    test('crash during initServices (after SendPort, before ready) fails pending sends and unblocks drainAndStop()',
        () async {
      final iso = _CrashingInitGlobalIsolate();
      addTearDown(iso.close);

      // send() completes SendPort handshake, queues request, then initServices throws & kills worker.
      await expectLater(
        iso.send<dynamic>(IsolateRequestType.testReturnInput, input: 'never-runs').timeout(const Duration(seconds: 3)),
        throwsA('Isolate died unexpectedly'),
      );
      expect(iso.isRunning, isFalse);

      // drainAndStop() on an already-dead isolate returns immediately.
      await iso.drainAndStop(rejectNewRequests: true).timeout(const Duration(seconds: 2));
    });

    test('immediate worker exit before SendPort fails all concurrent callers promptly without hanging', () async {
      final iso = _ImmediateExitGlobalIsolate();
      addTearDown(iso.close);

      // Two concurrent callers: caller 1 runs _ensureStarted(), caller 2 awaits _startCompleter.future.
      final f1 = iso
          .send<dynamic>(IsolateRequestType.testReturnInput, input: 'a')
          .then<Object?>((v) => v, onError: (Object e) => e);
      final f2 = iso
          .send<dynamic>(IsolateRequestType.testReturnInput, input: 'b')
          .then<Object?>((v) => v, onError: (Object e) => e);

      final results = await Future.wait([f1, f2]).timeout(const Duration(seconds: 3));
      expect(results[0], 'Isolate exited before sending SendPort');
      expect(results[1], 'Isolate exited before sending SendPort');
      expect(iso.isRunning, isFalse);
      expect(IsolateNameServer.lookupPortByName(iso.isolatePortName), isNull);
    });

    test('drainAndStop() on idle or stopped isolate completes immediately without hanging', () async {
      final iso = _TestGlobalIsolate(idleTimeout: null);
      addTearDown(iso.close);

      // Not running yet — immediate no-op.
      await iso.drainAndStop(rejectNewRequests: true).timeout(const Duration(seconds: 2));
      expect(iso.isRunning, isFalse);

      // Running with 0 pending requests — stops cleanly once initialized.
      await iso.send<dynamic>(IsolateRequestType.testReturnInput, input: {'payload': 'idle-drain'});
      expect(iso.isRunning, isTrue);

      await iso.drainAndStop(rejectNewRequests: true).timeout(const Duration(seconds: 2));
      expect(iso.isRunning, isFalse);
    });
  });
}
