// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'app_workload_runner.dart';

/// Standalone Web (WASM SQLite + Web Worker) benchmark entrypoint.
///
/// Run in Chrome/Brave with:
///   flutter run -d chrome --release -t test/benchmarks/web_benchmark_main.dart
///
/// Uses the exact same `sqlite3.wasm` and `drift_worker.js` assets from `web/` as
/// production BlueBubbles Web, running identical `standard_25k` app workloads and
/// printing chunked JSON to browser console / flutter stdout.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  runApp(const _WebBenchmarkApp());
}

int? _readJsHeapBytes() {
  try {
    final perf = web.window.performance as JSObject;
    final mem = perf['memory'];
    if (mem != null && mem.isA<JSObject>()) {
      final used = (mem as JSObject)['usedJSHeapSize'];
      if (used != null && used.isA<JSNumber>()) {
        return (used as JSNumber).toDartInt;
      }
    }
  } catch (_) {}
  return null;
}

class _WebBenchmarkApp extends StatefulWidget {
  const _WebBenchmarkApp();

  @override
  State<_WebBenchmarkApp> createState() => _WebBenchmarkAppState();
}

class _WebBenchmarkAppState extends State<_WebBenchmarkApp> {
  String _status = 'Initializing Drift Web (WASM SQLite) benchmark...';

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  void _log(String line) {
    print('[BB_WEB_BENCH] $line');
    if (mounted) setState(() => _status = line);
  }

  Future<void> _run() async {
    try {
      const profile = BenchmarkProfile.standard25k;
      final dbName = 'bb_bench_${DateTime.now().millisecondsSinceEpoch}';
      final wasmResult = await WasmDatabase.open(
        databaseName: dbName,
        sqlite3Uri: Uri.parse('sqlite3.wasm'),
        driftWorkerUri: Uri.parse('drift_worker.js'),
      );
      final implName = wasmResult.chosenImplementation.name;
      final missing = wasmResult.missingFeatures.map((f) => f.name).toList();
      final db = AppDatabase(wasmResult.resolvedExecutor);

      final harness = AppDbBenchmarkHarness(
        engineId: 'drift',
        engineLabel: 'Drift Web (WASM SQLite / $implName)',
        executionModel: 'Browser WASM SQLite ($implName) + Web Worker + FTS5',
        chats: DriftChatRepository(db),
        messages: DriftMessageRepository(db),
        attachments: DriftAttachmentRepository(db),
        handles: DriftHandleRepository(db),
        contacts: DriftContactRepository(db),
        stats: DriftStatsRepository(db),
        tx: DriftTransactionRunner(db),
        seedDataset: (dataset) async {
          final sw = Stopwatch()..start();
          await db.dropFtsTriggers();
          await db.transaction(() async {
            await db.batch((b) {
              b.insertAll(db.handlesTable, [
                for (final h in dataset.handles)
                  HandlesTableCompanion.insert(
                    id: Value(h.index + 1),
                    originalRowid: Value(h.originalRowId),
                    uniqueAddressAndService: h.uniqueKey,
                    address: h.address,
                    formattedAddress: Value(h.formattedAddress),
                    service: Value(h.service),
                  ),
              ]);
            });
            await db.batch((b) {
              b.insertAll(db.contactsV2Table, [
                for (final c in dataset.contacts)
                  ContactsV2TableCompanion.insert(
                    id: Value(c.index + 1),
                    nativeContactId: c.nativeContactId,
                    displayName: c.displayName,
                    firstName: Value(c.firstName),
                    lastName: Value(c.lastName),
                  ),
              ]);
              b.insertAll(db.contactHandlesTable, [
                for (final c in dataset.contacts)
                  for (final hi in c.handleIndexes)
                    ContactHandlesTableCompanion.insert(contactId: c.index + 1, handleId: hi + 1),
              ]);
            });
            await db.batch((b) {
              b.insertAll(db.chatsTable, [
                for (final c in dataset.chats)
                  ChatsTableCompanion.insert(
                    id: Value(c.index + 1),
                    guid: c.guid,
                    chatIdentifier: Value(c.chatIdentifier),
                    displayName: Value(c.displayName),
                    isPinned: Value(c.isPinned),
                    pinIndex: Value(c.pinIndex),
                    hasUnreadMessage: Value(c.hasUnreadMessage),
                    dateDeleted: Value(c.dateDeletedMs),
                  ),
              ]);
              b.insertAll(db.chatHandlesTable, [
                for (final c in dataset.chats)
                  for (var pos = 0; pos < c.handleIndexes.length; pos++)
                    ChatHandlesTableCompanion.insert(
                      chatId: c.index + 1,
                      handleId: c.handleIndexes[pos] + 1,
                      sortOrder: Value(pos),
                    ),
              ]);
            });
            const chunk = 2500;
            for (var start = 0; start < dataset.messages.length; start += chunk) {
              final end = (start + chunk < dataset.messages.length) ? start + chunk : dataset.messages.length;
              await db.batch((b) {
                b.insertAll(db.messagesTable, [
                  for (var i = start; i < end; i++)
                    () {
                      final m = dataset.messages[i];
                      return MessagesTableCompanion.insert(
                        id: Value(m.index + 1),
                        originalRowid: Value(m.originalRowId),
                        guid: Value(m.guid),
                        chatId: Value(m.chatIndex + 1),
                        handleFk: Value(m.handleIndex == null ? null : m.handleIndex! + 1),
                        handleId: Value(m.handleOriginalRowId),
                        messageText: Value(m.text),
                        dateCreated: Value(m.dateCreatedMs),
                        dateDelivered: Value(m.dateDeliveredMs),
                        dateRead: Value(m.dateReadMs),
                        isFromMe: Value(m.isFromMe),
                        associatedMessageGuid: Value(m.associatedMessageGuid),
                        associatedMessageType: Value(m.associatedMessageType),
                        associatedMessagePart: Value(m.associatedMessagePart),
                        hasReactions: Value(m.hasReactions),
                        isBookmarked: Value(m.isBookmarked),
                        hasAttachments: Value(m.hasAttachments),
                      );
                    }(),
                ]);
              });
            }
            for (var start = 0; start < dataset.attachments.length; start += chunk) {
              final end = (start + chunk < dataset.attachments.length) ? start + chunk : dataset.attachments.length;
              await db.batch((b) {
                b.insertAll(db.attachmentsTable, [
                  for (var i = start; i < end; i++)
                    () {
                      final a = dataset.attachments[i];
                      return AttachmentsTableCompanion.insert(
                        id: Value(a.index + 1),
                        originalRowid: Value(a.originalRowId),
                        guid: Value(a.guid),
                        messageId: Value(a.messageIndex + 1),
                        mimeType: Value(a.mimeType),
                        uti: Value(a.uti),
                        transferName: Value(a.transferName),
                        totalBytes: Value(a.totalBytes),
                        width: Value(a.width),
                        height: Value(a.height),
                      );
                    }(),
                ]);
              });
            }
            await db.batch((b) {
              for (var c = 0; c < dataset.chats.length; c++) {
                final latestIdx = dataset.chatLatestMessageIndex[c];
                if (latestIdx == null) continue;
                final latestMsg = dataset.messages[latestIdx];
                b.update(
                  db.chatsTable,
                  ChatsTableCompanion(
                    latestMessageId: Value(latestMsg.index + 1),
                    latestMessageDate: Value(latestMsg.dateCreatedMs),
                  ),
                  where: (t) => t.id.equals(c + 1),
                );
              }
            });
          });
          await db.recreateFtsTriggersAndRebuild();
          sw.stop();

          final heavyChat = dataset.chats.first;
          final heavyHandle = dataset.handles[heavyChat.handleIndexes.first];
          return SeededIds(
            seedElapsedMs: sw.elapsedMicroseconds / 1000.0,
            chatIds: [for (final c in dataset.chats) c.index + 1],
            chatGuids: [for (final c in dataset.chats) c.guid],
            handleIds: [for (final h in dataset.handles) h.index + 1],
            handleUniqueKeys: [for (final h in dataset.handles) h.uniqueKey],
            heavyChatId: 1,
            heavyChatGuid: heavyChat.guid,
            heavyChatHandleId: heavyHandle.index + 1,
            heavyChatHandleRowId: heavyHandle.originalRowId,
          );
        },
        measureDiskBytes: () async {
          try {
            final row = await db.customSelect('SELECT page_count * page_size AS sz FROM pragma_page_count(), pragma_page_size()').getSingle();
            final sz = row.read<int>('sz');
            return {'wasm_sqlite_pages': sz};
          } catch (_) {
            return const {};
          }
        },
        measureRssBytes: _readJsHeapBytes,
        measureMaxRssBytes: _readJsHeapBytes,
        dispose: () async {
          await db.close();
          try {
            final probed = await WasmDatabase.probe(
              sqlite3Uri: Uri.parse('sqlite3.wasm'),
              driftWorkerUri: Uri.parse('drift_worker.js'),
              databaseName: dbName,
            );
            for (final existing in probed.existingDatabases) {
              if (existing.$2 == dbName) {
                await probed.deleteDatabase(existing);
              }
            }
          } catch (_) {}
        },
      );

      final dataset = GeneratedDataset.build(profile);
      late Map<String, dynamic> runResult;
      try {
        runResult = await runAppBenchmarkSuite(harness: harness, dataset: dataset, onProgress: _log);
      } finally {
        await harness.dispose();
      }

      final payload = {
        'schemaVersion': 1,
        'platform': 'web_wasm',
        'platformLabel': 'Web Browser (WASM SQLite / $implName)',
        'generatedAtUtc': DateTime.now().toUtc().toIso8601String(),
        'environment': {
          'userAgent': web.window.navigator.userAgent,
          'storageImplementation': implName,
          'missingWebFeatures': missing,
          'objectBoxSupported': false,
          'note': 'ObjectBox has no Web/WASM engine; Drift unifies Web with the exact same repositories.',
        },
        'runs': [runResult],
      };

      final encoded = jsonEncode(payload);
      // Deliver JSON directly to the local benchmark server if hosted by scripts/run_db_benchmark.sh.
      try {
        await web.window
            .fetch(
              '/__bench_result'.toJS,
              web.RequestInit(
                method: 'POST',
                headers: {'Content-Type': 'application/json'}.jsify()! as web.HeadersInit,
                body: encoded.toJS,
              ),
            )
            .toDart;
      } catch (_) {}
      print('<<<BB_BENCH_JSON_START>>>');
      const chunkSize = 800;
      for (var i = 0; i < encoded.length; i += chunkSize) {
        final end = (i + chunkSize < encoded.length) ? i + chunkSize : encoded.length;
        print('<<<BB_BENCH_CHUNK>>>${encoded.substring(i, end)}');
      }
      print('<<<BB_BENCH_JSON_END>>>');
      _log('Web benchmark complete ($implName)!');
    } catch (e, s) {
      try {
        await web.window
            .fetch(
              '/__bench_error'.toJS,
              web.RequestInit(method: 'POST', body: '$e\n$s'.toJS),
            )
            .toDart;
      } catch (_) {}
      print('<<<BB_BENCH_ERROR>>> $e\n$s');
      _log('Web benchmark failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _status,
              style: const TextStyle(color: Colors.white, fontSize: 16),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
