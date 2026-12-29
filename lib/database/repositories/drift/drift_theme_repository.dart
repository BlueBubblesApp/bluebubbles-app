import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/entities/theme_entity.dart';
import 'package:bluebubbles/database/repositories/interfaces/theme_repository.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';

/// Drift/SQLite repository for querying and persisting [ThemeStruct] rows in `themes`.
class DriftThemeRepository implements ThemeRepository {
  DriftThemeRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<ThemeStruct>> getAll() async {
    final rows = await (_db.select(_db.themesTable)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    return rows.map(themeFromRow).toList();
  }

  @override
  Future<bool> isEmpty() async {
    final row = await (_db.select(_db.themesTable)..limit(1)).getSingleOrNull();
    return row == null;
  }

  @override
  Future<ThemeStruct?> findByName(String name) async {
    final row = await (_db.select(_db.themesTable)..where((t) => t.name.equals(name))).getSingleOrNull();
    return row == null ? null : themeFromRow(row);
  }

  @override
  Future<ThemeStruct> upsertTheme(ThemeStruct theme) async {
    final companion = themeToCompanion(theme);
    final row = await _db
        .into(_db.themesTable)
        .insertReturning(companion, onConflict: DoUpdate((_) => companion, target: [_db.themesTable.name]));
    theme.id = row.id;
    return themeFromRow(row);
  }

  @override
  Future<List<ThemeStruct>> bulkUpsertThemes(List<ThemeStruct> themes) async {
    if (themes.isEmpty) return [];

    return _db.transaction(() async {
      final results = <ThemeStruct>[];
      for (final theme in themes) {
        final companion = themeToCompanion(theme);
        final row = await _db
            .into(_db.themesTable)
            .insertReturning(companion, onConflict: DoUpdate((_) => companion, target: [_db.themesTable.name]));
        theme.id = row.id;
        results.add(themeFromRow(row));
      }
      return results;
    });
  }

  @override
  Future<int> deleteByName(String name) {
    return (_db.delete(_db.themesTable)..where((t) => t.name.equals(name))).go();
  }

  @override
  Future<int> deleteAll() {
    return _db.delete(_db.themesTable).go();
  }
}
