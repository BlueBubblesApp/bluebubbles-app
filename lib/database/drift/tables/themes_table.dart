import 'package:drift/drift.dart';

/// Drift table definition for persisted application themes (`themes`).
@DataClassName('ThemeRow')
class ThemesTable extends Table {
  @override
  String get tableName => 'themes';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  BoolColumn get gradientBg => boolean().withDefault(const Constant(false))();
  TextColumn get googleFont => text().nullable()();
  TextColumn get themeDataJson => text()();
}
