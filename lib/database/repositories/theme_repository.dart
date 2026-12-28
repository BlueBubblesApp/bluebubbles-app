import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/entities/theme_entity.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:drift/drift.dart';

/// Repository for querying and persisting [ThemeStruct] rows in the `themes` table.
class ThemeRepository {
  ThemeRepository(this._db);

  final AppDatabase _db;

  /// Returns all persisted themes ordered by ID ascending.
  Future<List<ThemeStruct>> getAll() async {
    final rows = await (_db.select(_db.themesTable)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    return rows.map(themeFromRow).toList();
  }

  /// Returns `true` when no themes are persisted.
  Future<bool> isEmpty() async {
    final row = await (_db.select(_db.themesTable)..limit(1)).getSingleOrNull();
    return row == null;
  }

  /// Finds a theme by its unique [name].
  Future<ThemeStruct?> findByName(String name) async {
    final row = await (_db.select(_db.themesTable)..where((t) => t.name.equals(name))).getSingleOrNull();
    return row == null ? null : themeFromRow(row);
  }

  /// Upserts [theme], resolving conflicts on `name` while preserving the existing ID.
  Future<ThemeStruct> upsertTheme(ThemeStruct theme) async {
    final companion = themeToCompanion(theme);
    final row = await _db
        .into(_db.themesTable)
        .insertReturning(companion, onConflict: DoUpdate((_) => companion, target: [_db.themesTable.name]));
    theme.id = row.id;
    return themeFromRow(row);
  }

  /// Bulk-upserts [themes] inside a single transaction, resolving conflicts on `name`.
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

  /// Deletes the theme with the given [name].
  Future<int> deleteByName(String name) {
    return (_db.delete(_db.themesTable)..where((t) => t.name.equals(name))).go();
  }

  /// Deletes all persisted themes.
  Future<int> deleteAll() {
    return _db.delete(_db.themesTable).go();
  }
}
