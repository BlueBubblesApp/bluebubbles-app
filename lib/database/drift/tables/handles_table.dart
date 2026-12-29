import 'package:drift/drift.dart';

/// Drift table definition for sender/participant handles (`handles`).
@DataClassName('HandleRow')
class HandlesTable extends Table {
  @override
  String get tableName => 'handles';

  IntColumn get id => integer().autoIncrement()();
  IntColumn get originalRowid => integer().nullable()();
  TextColumn get uniqueAddressAndService => text().unique()();
  TextColumn get address => text()();
  TextColumn get formattedAddress => text().nullable()();
  TextColumn get service => text().withDefault(const Constant('iMessage'))();
  TextColumn get country => text().nullable()();
  TextColumn get defaultEmail => text().nullable()();
  TextColumn get defaultPhone => text().nullable()();
  TextColumn get color => text().nullable()();
}
