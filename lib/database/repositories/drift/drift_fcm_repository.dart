import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/repositories/interfaces/fcm_repository.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';

/// Drift/SQLite repository for managing the singleton Firebase Cloud Messaging
/// configuration persisted in `fcm_data`.
class DriftFcmRepository implements FcmRepository {
  DriftFcmRepository(this._db);

  final AppDatabase _db;

  @override
  Future<FCMData?> getFcmData() async {
    final row =
        await (_db.select(_db.fcmDataTable)
              ..orderBy([(t) => OrderingTerm.asc(t.id)])
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : fcmDataFromRow(row);
  }

  @override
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

  @override
  Future<int> clearFcmData() {
    return _db.delete(_db.fcmDataTable).go();
  }
}
