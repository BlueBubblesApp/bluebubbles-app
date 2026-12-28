import 'package:drift/drift.dart';

/// Drift table definition for user-defined chat filter groups (`custom_groups`).
@DataClassName('CustomGroupRow')
class CustomGroupsTable extends Table {
  @override
  String get tableName => 'custom_groups';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get showUnreadBadge => boolean().withDefault(const Constant(true))();
}
