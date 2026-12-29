import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/io/fcm_data.dart' as obx;
import 'package:bluebubbles/database/repositories/interfaces/fcm_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_people_mappers.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;

/// ObjectBox repository for managing the singleton Firebase Cloud Messaging
/// configuration.
class ObjectBoxFcmRepository implements FcmRepository {
  ObjectBoxFcmRepository(this._store);

  final obx.Store _store;

  @override
  Future<FCMData?> getFcmData() async {
    return _store.runInTransaction(obx.TxMode.read, () {
      final query = (_store.box<obx.FCMData>().query()..order(obx.FCMData_.id)).build();
      try {
        final row = query.findFirst();
        return row == null ? null : fcmDataFromObx(row);
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<FCMData> saveFcmData(FCMData data) async {
    return _store.runInTransaction(obx.TxMode.write, () {
      final box = _store.box<obx.FCMData>();
      final query = (box.query()..order(obx.FCMData_.id)).build();
      final List<obx.FCMData> existing;
      try {
        existing = query.find();
      } finally {
        query.close();
      }

      if (existing.isEmpty) {
        final created = fcmDataToObx(data, overrideId: 0);
        final savedId = box.put(created);
        created.id = savedId;
        data.id = savedId;
        return fcmDataFromObx(created);
      }

      final keepId = existing.first.id!;
      if (existing.length > 1) {
        final extraIds = [
          for (final row in existing.skip(1))
            if (row.id != null && row.id! > 0) row.id!,
        ];
        if (extraIds.isNotEmpty) {
          box.removeMany(extraIds);
        }
      }

      final updated = fcmDataToObx(data, overrideId: keepId);
      final savedId = box.put(updated);
      updated.id = savedId;
      data.id = savedId;
      return fcmDataFromObx(updated);
    });
  }

  @override
  Future<int> clearFcmData() async {
    return _store.box<obx.FCMData>().removeAll();
  }
}
