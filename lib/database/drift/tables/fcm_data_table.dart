import 'package:drift/drift.dart';

/// Drift table definition for Firebase Cloud Messaging configuration (`fcm_data`).
@DataClassName('FcmDataRow')
class FcmDataTable extends Table {
  @override
  String get tableName => 'fcm_data';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get projectId => text().nullable()();
  TextColumn get storageBucket => text().nullable()();
  TextColumn get apiKey => text().nullable()();
  TextColumn get firebaseUrl => text().nullable()();
  TextColumn get clientId => text().nullable()();
  TextColumn get applicationId => text().nullable()();
}
