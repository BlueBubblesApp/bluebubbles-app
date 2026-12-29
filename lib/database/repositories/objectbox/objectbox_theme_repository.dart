import 'package:bluebubbles/database/entities/theme_entity.dart';
import 'package:bluebubbles/database/io/theme.dart' as obx;
import 'package:bluebubbles/database/repositories/interfaces/theme_repository.dart';
import 'package:bluebubbles/database/repositories/objectbox/objectbox_people_mappers.dart';
import 'package:bluebubbles/generated/objectbox.g.dart' as obx;

/// ObjectBox repository for querying and persisting [ThemeStruct] records.
class ObjectBoxThemeRepository implements ThemeRepository {
  ObjectBoxThemeRepository(this._store);

  final obx.Store _store;

  @override
  Future<List<ThemeStruct>> getAll() async {
    return _store.runInTransaction(obx.TxMode.read, () {
      final query = (_store.box<obx.ThemeStruct>().query()..order(obx.ThemeStruct_.id)).build();
      try {
        return query.find().map(themeFromObx).toList();
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<bool> isEmpty() async {
    return _store.box<obx.ThemeStruct>().isEmpty();
  }

  @override
  Future<ThemeStruct?> findByName(String name) async {
    return _store.runInTransaction(obx.TxMode.read, () {
      final row = _findByNameInTx(_store.box<obx.ThemeStruct>(), name);
      return row == null ? null : themeFromObx(row);
    });
  }

  @override
  Future<ThemeStruct> upsertTheme(ThemeStruct theme) async {
    return _store.runInTransaction(obx.TxMode.write, () {
      return _upsertThemeInTx(_store.box<obx.ThemeStruct>(), theme);
    });
  }

  @override
  Future<List<ThemeStruct>> bulkUpsertThemes(List<ThemeStruct> themes) async {
    if (themes.isEmpty) return [];
    return _store.runInTransaction(obx.TxMode.write, () {
      final box = _store.box<obx.ThemeStruct>();
      return [for (final theme in themes) _upsertThemeInTx(box, theme)];
    });
  }

  @override
  Future<int> deleteByName(String name) async {
    return _store.runInTransaction(obx.TxMode.write, () {
      final query = _store.box<obx.ThemeStruct>().query(obx.ThemeStruct_.name.equals(name, caseSensitive: true)).build();
      try {
        return query.remove();
      } finally {
        query.close();
      }
    });
  }

  @override
  Future<int> deleteAll() async {
    return _store.box<obx.ThemeStruct>().removeAll();
  }

  obx.ThemeStruct? _findByNameInTx(obx.Box<obx.ThemeStruct> box, String name) {
    final query = box.query(obx.ThemeStruct_.name.equals(name, caseSensitive: true)).build();
    try {
      return query.findFirst();
    } finally {
      query.close();
    }
  }

  ThemeStruct _upsertThemeInTx(obx.Box<obx.ThemeStruct> box, ThemeStruct theme) {
    final existing = _findByNameInTx(box, theme.name);
    final obxTheme = themeToObx(theme, overrideId: existing?.id ?? 0);
    final savedId = box.put(obxTheme);
    obxTheme.id = savedId;
    theme.id = savedId;
    return themeFromObx(obxTheme);
  }
}
