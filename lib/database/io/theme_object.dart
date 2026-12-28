import 'package:objectbox/objectbox.dart';

import 'theme_entry.dart';

/// Legacy ObjectBox entity struct used solely by `lib/generated/objectbox.g.dart`
/// for native ObjectBox → Drift migration and baseline benchmarks.
@Deprecated('Use ThemeStruct instead')
@Entity()
class ThemeObject {
  int? id;

  @Unique()
  String? name;

  bool selectedLightTheme;
  bool selectedDarkTheme;
  bool gradientBg;
  bool previousLightTheme;
  bool previousDarkTheme;

  @Backlink('themeObject')
  final themeEntries = ToMany<ThemeEntry>();

  ThemeObject({
    this.id,
    this.name,
    this.selectedLightTheme = false,
    this.selectedDarkTheme = false,
    this.gradientBg = false,
    this.previousLightTheme = false,
    this.previousDarkTheme = false,
  });
}
