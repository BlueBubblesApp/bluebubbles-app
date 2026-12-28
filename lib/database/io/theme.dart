import 'package:objectbox/objectbox.dart';

/// Legacy ObjectBox entity struct used solely by `lib/generated/objectbox.g.dart`
/// for native ObjectBox → Drift migration and baseline benchmarks.
@Entity()
class ThemeStruct {
  int? id;

  @Unique()
  String name;

  bool gradientBg;
  String googleFont;
  String dbThemeData;

  ThemeStruct({
    this.id,
    required this.name,
    this.gradientBg = false,
    this.googleFont = 'Default',
    this.dbThemeData = '',
  }) {
    if (googleFont.isEmpty) googleFont = 'Default';
  }
}
