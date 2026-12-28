import 'package:bluebubbles/database/entities/theme_entity.dart';

/// Persistence contract for [ThemeStruct] records.
abstract interface class ThemeRepository {
  /// Returns all persisted themes ordered by ID ascending.
  Future<List<ThemeStruct>> getAll();

  /// Returns `true` when no themes are persisted.
  Future<bool> isEmpty();

  /// Finds a theme by its unique [name].
  Future<ThemeStruct?> findByName(String name);

  /// Upserts [theme], resolving conflicts on `name` while preserving the existing ID.
  Future<ThemeStruct> upsertTheme(ThemeStruct theme);

  /// Bulk-upserts [themes] inside a single transaction, resolving conflicts on `name`.
  Future<List<ThemeStruct>> bulkUpsertThemes(List<ThemeStruct> themes);

  /// Deletes the theme with the given [name].
  Future<int> deleteByName(String name);

  /// Deletes all persisted themes.
  Future<int> deleteAll();
}
