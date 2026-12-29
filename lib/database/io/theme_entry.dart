import 'package:objectbox/objectbox.dart';

import 'theme_object.dart';

/// Legacy ObjectBox entity struct used solely by `lib/generated/objectbox.g.dart`
/// for native ObjectBox → Drift migration and baseline benchmarks.
@Entity()
class ThemeEntry {
  int? id;
  int? themeId;
  String? name;
  bool? isFont;
  int? fontSize;
  int? fontWeight;
  String? dbColor;

  // ignore: deprecated_member_use_from_same_package
  final themeObject = ToOne<ThemeObject>();

  ThemeEntry({
    this.id,
    this.themeId,
    this.name,
    this.dbColor,
    this.isFont,
    this.fontSize,
    this.fontWeight,
  });
}
