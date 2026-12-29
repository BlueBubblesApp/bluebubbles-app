import 'package:bluebubbles/database/migration/migration_progress.dart';
import 'package:bluebubbles/database/storage_engine.dart';
import 'package:flutter/material.dart';

enum _MigrationPhase { idle, migrating, startingFresh, failed }

/// Full-screen migration flow used when upgrading or switching between storage
/// engines (e.g., `ObjectBox (Legacy)` <-> `SQLite (Drift)`, or any future engine).
///
/// Decoupled from all database implementations via callbacks so it can run
/// before app services are initialized and be tested in isolation.
class DatabaseMigrationScreen extends StatefulWidget {
  const DatabaseMigrationScreen({
    super.key,
    required this.onMigrate,
    required this.onStartFresh,
    required this.onMigrationComplete,
    this.sourceEngine = DatabaseStorageEngine.objectbox,
    this.targetEngine = DatabaseStorageEngine.drift,
  });

  /// Storage engine being migrated away from.
  final DatabaseStorageEngine sourceEngine;

  /// Target storage engine being migrated into.
  final DatabaseStorageEngine targetEngine;

  /// Runs the database migration and reports incremental progress via the
  /// provided callback.
  final Future<MigrationResult> Function(void Function(MigrationProgress progress) onProgress) onMigrate;

  /// Clears/skips migration and initializes a fresh database that will resync
  /// from the server while preserving server connection and preferences.
  final Future<void> Function() onStartFresh;

  /// Invoked after [onMigrate] completes with [MigrationResult.success] == true.
  final Future<void> Function(MigrationResult result) onMigrationComplete;

  @override
  State<DatabaseMigrationScreen> createState() => _DatabaseMigrationScreenState();
}

class _DatabaseMigrationScreenState extends State<DatabaseMigrationScreen> {
  _MigrationPhase _phase = _MigrationPhase.idle;
  MigrationProgress? _progress;
  String? _errorMessage;

  bool get _isBusy => _phase == _MigrationPhase.migrating || _phase == _MigrationPhase.startingFresh;

  Future<void> _startMigration() async {
    if (_isBusy) return;

    setState(() {
      _phase = _MigrationPhase.migrating;
      _progress = null;
      _errorMessage = null;
    });

    try {
      final result = await widget.onMigrate((progress) {
        if (!mounted) return;
        setState(() {
          _progress = progress;
        });
      });

      if (!mounted) return;

      if (result.success) {
        await widget.onMigrationComplete(result);
      } else {
        setState(() {
          _phase = _MigrationPhase.failed;
          _errorMessage = result.error ?? 'An unexpected error occurred during migration.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _MigrationPhase.failed;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _confirmAndStartFresh() async {
    if (_isBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final colorScheme = theme.colorScheme;
        return AlertDialog(
          icon: Icon(Icons.refresh_rounded, color: colorScheme.primary),
          title: const Text('Start Fresh?'),
          content: const Text(
            'Your server connection, settings, and preferences will be preserved. '
            'Your chats and messages will be resynced fresh from your BlueBubbles server.\n\n'
            'Your original database backup will remain untouched until you remove it.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Start Fresh')),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _phase = _MigrationPhase.startingFresh;
      _errorMessage = null;
    });

    try {
      await widget.onStartFresh();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _MigrationPhase.failed;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return PopScope(
      canPop: !_isBusy,
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Card(
                  elevation: 0,
                  color: colorScheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                    side: BorderSide(color: colorScheme.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: switch (_phase) {
                      _MigrationPhase.idle => _buildIdleContent(theme),
                      _MigrationPhase.migrating => _buildMigratingContent(theme),
                      _MigrationPhase.startingFresh => _buildStartingFreshContent(theme),
                      _MigrationPhase.failed => _buildFailedContent(theme),
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBadge(ThemeData theme, {required IconData icon, bool isError = false}) {
    final colorScheme = theme.colorScheme;
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: isError ? colorScheme.errorContainer : colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Icon(icon, size: 32, color: isError ? colorScheme.onErrorContainer : colorScheme.onPrimaryContainer),
    );
  }

  Widget _buildIdleContent(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isUpgradeToDrift =
        widget.sourceEngine == DatabaseStorageEngine.objectbox && widget.targetEngine == DatabaseStorageEngine.drift;
    final title = isUpgradeToDrift ? 'Database Upgrade Required' : 'Switch to ${widget.targetEngine.displayName}';
    final description = isUpgradeToDrift
        ? 'BlueBubbles has upgraded to a faster, unified database. '
              'Migrate your existing data to keep everything right where you left it — '
              'your original database stays safely backed up.'
        : 'Migrate your current ${widget.sourceEngine.displayName} data into ${widget.targetEngine.displayName} '
              'and switch live. Your original database stays safely intact.';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: _buildBadge(theme, icon: Icons.storage_rounded)),
        const SizedBox(height: 20),
        Text(
          title,
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Text(
          description,
          style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant, height: 1.45),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: colorScheme.surfaceContainer, borderRadius: BorderRadius.circular(14)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_user_outlined, size: 20, color: colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Migrating keeps all your chats, messages, contacts, custom groups, and custom themes.',
                  style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant, height: 1.4),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _startMigration,
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
          child: const Text('Migrate My Data'),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _confirmAndStartFresh,
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
          child: const Text('Start Fresh (Resync from Server)'),
        ),
      ],
    );
  }

  Widget _buildMigratingContent(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final progress = _progress;

    final clampedFraction = progress != null ? progress.overallFraction.clamp(0.0, 1.0) : 0.0;
    final double? indicatorValue = (progress != null && progress.overallFraction > 0) ? clampedFraction : null;
    final percentage = (clampedFraction * 100).round();
    final stageLabel = (progress != null && progress.label.isNotEmpty) ? progress.label : 'Preparing migration...';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: _buildBadge(theme, icon: Icons.storage_rounded)),
        const SizedBox(height: 20),
        Text(
          'Migrating Your Data',
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Please keep BlueBubbles open until migration to ${widget.targetEngine.displayName} completes.',
          style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant, height: 1.45),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            Expanded(
              child: Text(
                stageLabel,
                style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '$percentage%',
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: colorScheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(value: indicatorValue, minHeight: 8),
        ),
        if (progress != null && progress.totalItems > 0) ...[
          const SizedBox(height: 10),
          Text(
            '${progress.completedItems} / ${progress.totalItems}',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            textAlign: TextAlign.end,
          ),
        ],
      ],
    );
  }

  Widget _buildStartingFreshContent(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: _buildBadge(theme, icon: Icons.refresh_rounded)),
        const SizedBox(height: 20),
        Text(
          'Preparing Fresh Database',
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Keeping your server connection and settings while preparing to resync from your server.',
          style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant, height: 1.45),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 28),
        ClipRRect(borderRadius: BorderRadius.circular(8), child: const LinearProgressIndicator(minHeight: 8)),
      ],
    );
  }

  Widget _buildFailedContent(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final errorText = _errorMessage ?? 'An unexpected error occurred during migration.';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: _buildBadge(theme, icon: Icons.error_outline_rounded, isError: true)),
        const SizedBox(height: 20),
        Text(
          'Migration Failed',
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colorScheme.error.withValues(alpha: 0.3)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 20, color: colorScheme.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  errorText,
                  style: textTheme.bodyMedium?.copyWith(color: colorScheme.onErrorContainer, height: 1.4),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.shield_outlined, size: 18, color: colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Your original ${widget.sourceEngine.shortName} data was left untouched and remains safely backed up.',
                style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant, height: 1.4),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _startMigration,
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
          child: const Text('Retry Migration'),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _confirmAndStartFresh,
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
          child: const Text('Start Fresh Instead'),
        ),
      ],
    );
  }
}
