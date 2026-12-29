import 'dart:async';

import 'package:bluebubbles/app/layouts/startup/database_migration_screen.dart';
import 'package:bluebubbles/database/migration/migration_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildSubject({
    required Future<MigrationResult> Function(void Function(MigrationProgress progress) onProgress) onMigrate,
    required Future<void> Function() onStartFresh,
    required Future<void> Function(MigrationResult result) onMigrationComplete,
  }) {
    return MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: DatabaseMigrationScreen(
        onMigrate: onMigrate,
        onStartFresh: onStartFresh,
        onMigrationComplete: onMigrationComplete,
      ),
    );
  }

  group('DatabaseMigrationScreen', () {
    testWidgets('renders idle UI with both migration and start-fresh options', (tester) async {
      await tester.pumpWidget(
        buildSubject(
          onMigrate: (_) async => const MigrationResult(success: true, migratedCounts: {}),
          onStartFresh: () async {},
          onMigrationComplete: (_) async {},
        ),
      );

      expect(find.text('Database Upgrade Required'), findsOneWidget);
      expect(find.textContaining('faster, unified database'), findsOneWidget);
      expect(find.textContaining('safely backed up'), findsOneWidget);

      final migrateButton = find.widgetWithText(FilledButton, 'Migrate My Data');
      final freshButton = find.widgetWithText(OutlinedButton, 'Start Fresh (Resync from Server)');
      expect(migrateButton, findsOneWidget);
      expect(freshButton, findsOneWidget);

      final popScope = tester.widget<PopScope>(find.byType(PopScope));
      expect(popScope.canPop, isTrue);
    });

    testWidgets('migrating shows progress updates and invokes onMigrationComplete on success', (tester) async {
      final completer = Completer<MigrationResult>();
      void Function(MigrationProgress)? emitProgress;
      MigrationResult? completedResult;
      var completeCalls = 0;

      await tester.pumpWidget(
        buildSubject(
          onMigrate: (onProgress) {
            emitProgress = onProgress;
            return completer.future;
          },
          onStartFresh: () async {},
          onMigrationComplete: (result) async {
            completeCalls++;
            completedResult = result;
          },
        ),
      );

      await tester.tap(find.text('Migrate My Data'));
      await tester.pump();

      expect(find.text('Migrating Your Data'), findsOneWidget);
      expect(find.text('Preparing migration...'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);

      final migratingPopScope = tester.widget<PopScope>(find.byType(PopScope));
      expect(migratingPopScope.canPop, isFalse);

      var indicator = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
      expect(indicator.value, isNull);

      // Zero-fraction stage keeps indicator indeterminate and hides item counter when totalItems == 0.
      emitProgress!(
        const MigrationProgress(
          stage: MigrationStage.opening,
          label: 'Opening legacy database...',
          completedItems: 0,
          totalItems: 0,
          overallFraction: 0.0,
        ),
      );
      await tester.pump();

      expect(find.text('Opening legacy database...'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('0 / 0'), findsNothing);
      indicator = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
      expect(indicator.value, isNull);

      // Mid-migration progress updates determinate bar, percentage, label, and item counter.
      emitProgress!(
        const MigrationProgress(
          stage: MigrationStage.messages,
          label: 'Migrating messages...',
          completedItems: 450,
          totalItems: 1000,
          overallFraction: 0.55,
        ),
      );
      await tester.pump();

      expect(find.text('Migrating messages...'), findsOneWidget);
      expect(find.text('55%'), findsOneWidget);
      expect(find.text('450 / 1000'), findsOneWidget);
      indicator = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
      expect(indicator.value, closeTo(0.55, 0.001));

      // Clamps fractions above 1.0 safely.
      emitProgress!(
        const MigrationProgress(
          stage: MigrationStage.finalizing,
          label: 'Finalizing migration...',
          completedItems: 1,
          totalItems: 1,
          overallFraction: 1.25,
        ),
      );
      await tester.pump();

      expect(find.text('100%'), findsOneWidget);
      indicator = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
      expect(indicator.value, 1.0);

      // Complete migration.
      const successResult = MigrationResult(
        success: true,
        migratedCounts: {MigrationTable.chats: 10, MigrationTable.messages: 1000},
      );
      completer.complete(successResult);
      await tester.pumpAndSettle();

      expect(completeCalls, 1);
      expect(completedResult, same(successResult));
    });

    testWidgets('failed migration shows error state and retry succeeds', (tester) async {
      var attempts = 0;
      MigrationResult? completedResult;

      await tester.pumpWidget(
        buildSubject(
          onMigrate: (onProgress) async {
            attempts++;
            if (attempts == 1) {
              return const MigrationResult(
                success: false,
                migratedCounts: {},
                error: 'Disk full while writing unified database',
              );
            }
            onProgress(
              const MigrationProgress(
                stage: MigrationStage.done,
                label: 'Migration complete',
                completedItems: 25,
                totalItems: 25,
                overallFraction: 1.0,
              ),
            );
            return const MigrationResult(success: true, migratedCounts: {MigrationTable.chats: 25});
          },
          onStartFresh: () async {},
          onMigrationComplete: (result) async {
            completedResult = result;
          },
        ),
      );

      await tester.tap(find.text('Migrate My Data'));
      await tester.pumpAndSettle();

      expect(attempts, 1);
      expect(completedResult, isNull);
      expect(find.text('Migration Failed'), findsOneWidget);
      expect(find.text('Disk full while writing unified database'), findsOneWidget);
      expect(find.textContaining('ObjectBox data was left untouched'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry Migration'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Start Fresh Instead'), findsOneWidget);

      final failedPopScope = tester.widget<PopScope>(find.byType(PopScope));
      expect(failedPopScope.canPop, isTrue);

      await tester.tap(find.text('Retry Migration'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(completedResult, isNotNull);
      expect(completedResult!.success, isTrue);
      expect(completedResult!.migratedCounts, {MigrationTable.chats: 25});
    });

    testWidgets('thrown exception from onMigrate transitions to failed state', (tester) async {
      await tester.pumpWidget(
        buildSubject(
          onMigrate: (_) async => throw StateError('Corrupt ObjectBox store'),
          onStartFresh: () async {},
          onMigrationComplete: (_) async {},
        ),
      );

      await tester.tap(find.text('Migrate My Data'));
      await tester.pumpAndSettle();

      expect(find.text('Migration Failed'), findsOneWidget);
      expect(find.textContaining('Corrupt ObjectBox store'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry Migration'), findsOneWidget);
    });

    testWidgets('tapping Start Fresh opens confirmation dialog and invokes onStartFresh only after confirming', (
      tester,
    ) async {
      var startFreshCalls = 0;
      final freshCompleter = Completer<void>();

      await tester.pumpWidget(
        buildSubject(
          onMigrate: (_) async => const MigrationResult(success: true, migratedCounts: {}),
          onStartFresh: () {
            startFreshCalls++;
            return freshCompleter.future;
          },
          onMigrationComplete: (_) async {},
        ),
      );

      // Tap Start Fresh -> opens dialog, Cancel does not invoke callback.
      await tester.tap(find.text('Start Fresh (Resync from Server)'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Start Fresh?'), findsOneWidget);
      expect(find.textContaining('server connection, settings, and preferences will be preserved'), findsOneWidget);
      expect(startFreshCalls, 0);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(startFreshCalls, 0);
      expect(find.text('Database Upgrade Required'), findsOneWidget);

      // Tap Start Fresh again -> confirm invokes onStartFresh and locks back navigation while running.
      await tester.tap(find.text('Start Fresh (Resync from Server)'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Start Fresh'));
      await tester.pump();

      expect(startFreshCalls, 1);
      expect(find.text('Preparing Fresh Database'), findsOneWidget);
      final busyPopScope = tester.widget<PopScope>(find.byType(PopScope));
      expect(busyPopScope.canPop, isFalse);

      freshCompleter.complete();
      await tester.pump();
    });

    testWidgets('Start Fresh Instead from failed state also requires confirmation', (tester) async {
      var startFreshCalls = 0;

      await tester.pumpWidget(
        buildSubject(
          onMigrate: (_) async => const MigrationResult(success: false, migratedCounts: {}, error: 'Read error'),
          onStartFresh: () async {
            startFreshCalls++;
          },
          onMigrationComplete: (_) async {},
        ),
      );

      await tester.tap(find.text('Migrate My Data'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start Fresh Instead'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(startFreshCalls, 0);

      await tester.tap(find.widgetWithText(FilledButton, 'Start Fresh'));
      await tester.pump();

      expect(startFreshCalls, 1);
    });
  });
}
