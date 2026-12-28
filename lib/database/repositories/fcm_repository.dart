import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';

/// Repository for managing the singleton Firebase Cloud Messaging configuration
/// persisted in `fcm_data`.
class FcmRepository {
  FcmRepository(this._db);

  final AppDatabase _db;

  /// Returns the persisted [FCMData] row, or `null` if none is stored.
  Future<FCMData?> getFcmData() async {
    final row =
        await (_db.select(_db.fcmDataTable)
              ..orderBy([(t) => OrderingTerm.asc(t.id)])
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : fcmDataFromRow(row);
  }

  /// Saves [data] while guaranteeing at most one row exists in `fcm_data`.
  ///
  /// Updates the existing singleton row in place (preserving its primary key) and
  /// cleans up any stale extra rows if present.
  Future<FCMData> saveFcmData(FCMData data) {
    return _db.transaction(() async {
      final existing = await (_db.select(_db.fcmDataTable)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
      final companion = fcmDataToCompanion(data);

      if (existing.isEmpty) {
        final inserted = await _db.into(_db.fcmDataTable).insertReturning(companion);
        data.id = inserted.id;
        return fcmDataFromRow(inserted);
      }

      final keepId = existing.first.id;
      if (existing.length > 1) {
        await (_db.delete(_db.fcmDataTable)..where((t) => t.id.isNotValue(keepId))).go();
      }

      final updated = await (_db.update(_db.fcmDataTable)..where((t) => t.id.equals(keepId))).writeReturning(companion);
      final row = updated.first;
      data.id = row.id;
      return fcmDataFromRow(row);
    });
  }

  /// Removes all rows from `fcm_data`.
  Future<int> clearFcmData() {
    return _db.delete(_db.fcmDataTable).go();
  }
}
