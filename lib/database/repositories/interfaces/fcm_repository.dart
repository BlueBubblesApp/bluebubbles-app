import 'package:bluebubbles/database/entities/fcm_data_entity.dart';

/// Persistence contract for the singleton Firebase Cloud Messaging configuration.
abstract interface class FcmRepository {
  /// Returns the persisted [FCMData] row, or `null` if none is stored.
  Future<FCMData?> getFcmData();

  /// Saves [data] while guaranteeing at most one row exists.
  Future<FCMData> saveFcmData(FCMData data);

  /// Removes all persisted FCM configuration rows.
  Future<int> clearFcmData();
}
