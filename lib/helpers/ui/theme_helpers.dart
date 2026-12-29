import 'dart:math';

import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/helpers/ui/system_ui_overlay_style_helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/window_effects.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_acrylic/flutter_acrylic.dart';
import 'package:get/get.dart';

class HexColor extends Color {
  HexColor(final String hexColor) : super(_getColorFromHex(hexColor));

  static int _getColorFromHex(String hexColor) {
    hexColor = hexColor.toUpperCase().replaceAll("#", "");
    if (hexColor.length == 6) {
      hexColor = "FF$hexColor";
    }
    return int.parse(hexColor, radix: 16);
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is HexColor && other.toARGB32() == toARGB32();
  }

  @override
  int get hashCode => toARGB32().hashCode;
}

@immutable
class BubbleColors extends ThemeExtension<BubbleColors> {
  const BubbleColors({
    this.iMessageBubbleColor,
    this.oniMessageBubbleColor,
    this.smsBubbleColor,
    this.onSmsBubbleColor,
    this.receivedBubbleColor,
    this.onReceivedBubbleColor,
  });

  final Color? iMessageBubbleColor;
  final Color? oniMessageBubbleColor;
  final Color? smsBubbleColor;
  final Color? onSmsBubbleColor;
  final Color? receivedBubbleColor;
  final Color? onReceivedBubbleColor;

  @override
  BubbleColors copyWith({
    Color? iMessageBubbleColor,
    Color? oniMessageBubbleColor,
    Color? smsBubbleColor,
    Color? onSmsBubbleColor,
    Color? receivedBubbleColor,
    Color? onReceivedBubbleColor,
  }) {
    return BubbleColors(
      iMessageBubbleColor: iMessageBubbleColor ?? this.iMessageBubbleColor,
      oniMessageBubbleColor: oniMessageBubbleColor ?? this.oniMessageBubbleColor,
      smsBubbleColor: smsBubbleColor ?? this.smsBubbleColor,
      onSmsBubbleColor: onSmsBubbleColor ?? this.onSmsBubbleColor,
      receivedBubbleColor: receivedBubbleColor ?? this.receivedBubbleColor,
      onReceivedBubbleColor: onReceivedBubbleColor ?? this.onReceivedBubbleColor,
    );
  }

  @override
  BubbleColors lerp(ThemeExtension<BubbleColors>? other, double t) {
    if (other is! BubbleColors) {
      return this;
    }
    return BubbleColors(
      iMessageBubbleColor: Color.lerp(iMessageBubbleColor, other.iMessageBubbleColor, t),
      oniMessageBubbleColor: Color.lerp(oniMessageBubbleColor, other.oniMessageBubbleColor, t),
      smsBubbleColor: Color.lerp(smsBubbleColor, other.smsBubbleColor, t),
      onSmsBubbleColor: Color.lerp(onSmsBubbleColor, other.onSmsBubbleColor, t),
      receivedBubbleColor: Color.lerp(receivedBubbleColor, other.receivedBubbleColor, t),
      onReceivedBubbleColor: Color.lerp(onReceivedBubbleColor, other.onReceivedBubbleColor, t),
    );
  }
}

@immutable
class BubbleText extends ThemeExtension<BubbleText> {
  const BubbleText({required this.bubbleText});

  final TextStyle bubbleText;

  @override
  BubbleText copyWith({TextStyle? bubbleText}) {
    return BubbleText(bubbleText: bubbleText ?? this.bubbleText);
  }

  @override
  BubbleText lerp(ThemeExtension<BubbleText>? other, double t) {
    if (other is! BubbleText) {
      return this;
    }
    return BubbleText(bubbleText: TextStyle.lerp(bubbleText, other.bubbleText, t)!);
  }
}

extension EmojiFontFallback on ThemeData {
  /// Windows' own font fallback misses newer emoji (e.g. U+1FAEA), so name the emoji font explicitly. Apply to every
  /// theme handed to a [Theme] widget, including per-chat themes resolved from [ThemeStruct]. No-op elsewhere.
  ThemeData get withEmojiFallback => !Capabilities.isWindows
      ? this
      : copyWith(
          textTheme: textTheme.apply(fontFamilyFallback: const ["Segoe UI Emoji"]),
          extensions: extensions.values.map(
            (e) => e is BubbleText
                ? e.copyWith(bubbleText: e.bubbleText.apply(fontFamilyFallback: const ["Segoe UI Emoji"]))
                : e,
          ),
        );
}

/// Mixin to provide settings widgets with easy access to the commonly used
/// theming values
/// The active skin, for code without a [BuildContext] or [ThemeHelpers] (static styles, state classes, services).
///
/// Widgets keep using `iOS` / `material` / `samsung` from [ThemeHelpers] or [BuildContextThemeHelpers]; both
/// read from here, so there's one definition of "which skin is on".
abstract final class CurrentSkin {
  static Skins get value => SettingsSvc.settings.skin.value;

  static bool get iOS => value == Skins.iOS;

  static bool get material => value == Skins.Material;

  static bool get samsung => value == Skins.Samsung;
}

mixin ThemeHelpers<T extends StatefulWidget> on State<T> {
  /// iOS skin [ListTile] subtitle [TextStyle]s
  TextStyle get iosSubtitle => context.theme.textTheme.labelLarge!.copyWith(
    color: ThemeSvc.inDarkMode(context)
        ? (SettingsSvc.settings.windowEffect.value != WindowEffect.disabled
              ? context.theme.colorScheme.onSurfaceVariant
              : context.theme.colorScheme.onSurface)
        : (SettingsSvc.settings.windowEffect.value != WindowEffect.disabled
              ? context.theme.colorScheme.onSurface
              : context.theme.colorScheme.onSurfaceVariant),
    fontWeight: FontWeight.w300,
  );

  /// Material / Samsung skin [ListTile] subtitle [TextStyle]s
  TextStyle get materialSubtitle => context.theme.textTheme.labelLarge!.copyWith(
    color: context.theme.colorScheme.primary,
    fontWeight: FontWeight.bold,
  );

  /// Header / background color on settings pages
  Color get headerColor =>
      (ThemeSvc.inDarkMode(context)
              ? context.theme.colorScheme.surface
              : context.theme.colorScheme.surfaceContainerHighest)
          .withAlpha(SettingsSvc.settings.windowEffect.value != WindowEffect.disabled ? 20 : 255);

  /// Tile / foreground color on settings pages
  Color get tileColor =>
      (ThemeSvc.inDarkMode(context)
              ? context.theme.colorScheme.surfaceContainerHighest
              : context.theme.colorScheme.surface)
          .withAlpha(SettingsSvc.settings.windowEffect.value != WindowEffect.disabled ? 100 : 255);

  /// Whether or not to use tablet mode
  bool get showAltLayout {
    if (!SettingsSvc.settings.tabletMode.value || LifecycleSvc.isBubble) return false;
    final size = MediaQuery.sizeOf(context);
    final isPhone = size.shortestSide < 600;
    return (!isPhone || size.width / size.height > 0.8) && size.width > 600;
  }

  bool get showAltLayoutContextless =>
      SettingsSvc.settings.tabletMode.value &&
      (!Get.context!.isPhone || Get.context!.width / Get.context!.height > 0.8) &&
      Get.context!.width > 600 &&
      !LifecycleSvc.isBubble;

  bool get iOS => CurrentSkin.iOS;

  bool get material => CurrentSkin.material;

  bool get samsung => CurrentSkin.samsung;

  Brightness get brightness => context.theme.colorScheme.brightness;
}

/// Extension to provide BuildContext with easy access to commonly used theme helper values
extension BuildContextThemeHelpers on BuildContext {
  bool get iOS => CurrentSkin.iOS;

  bool get material => CurrentSkin.material;

  bool get samsung => CurrentSkin.samsung;

  Color get _headerColor =>
      (ThemeSvc.inDarkMode(this) ? theme.colorScheme.surface : theme.colorScheme.surfaceContainerHighest).withAlpha(
        SettingsSvc.settings.windowEffect.value != WindowEffect.disabled ? 20 : 255,
      );

  Color get _tileColor =>
      (ThemeSvc.inDarkMode(this) ? theme.colorScheme.surfaceContainerHighest : theme.colorScheme.surface).withAlpha(
        SettingsSvc.settings.windowEffect.value != WindowEffect.disabled ? 100 : 255,
      );

  Color get headerColor => _headerColor;

  Color get tileColor => _tileColor;

  /// iOS skin [ListTile] subtitle [TextStyle] — mirrors [ThemeHelpers.iosSubtitle]
  /// for the rare `StatelessWidget` that needs it without a `CustomState`.
  TextStyle get iosSubtitle => theme.textTheme.labelLarge!.copyWith(
    color: ThemeSvc.inDarkMode(this)
        ? (SettingsSvc.settings.windowEffect.value != WindowEffect.disabled
              ? theme.colorScheme.onSurfaceVariant
              : theme.colorScheme.onSurface)
        : (SettingsSvc.settings.windowEffect.value != WindowEffect.disabled
              ? theme.colorScheme.onSurface
              : theme.colorScheme.onSurfaceVariant),
    fontWeight: FontWeight.w300,
  );

  /// Material / Samsung skin [ListTile] subtitle [TextStyle] — mirrors
  /// [ThemeHelpers.materialSubtitle].
  TextStyle get materialSubtitle =>
      theme.textTheme.labelLarge!.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.bold);
}

extension ColorSchemeHelpers on ColorScheme {
  Color get iMessageBubble =>
      HSLColor.fromColor(primary).colorfulness < HSLColor.fromColor(primaryContainer).colorfulness
      ? primary
      : primaryContainer;

  Color get oniMessageBubble => iMessageBubble == primary ? onPrimary : onPrimaryContainer;

  Color get smsBubble => HSLColor.fromColor(primary).colorfulness > HSLColor.fromColor(primaryContainer).colorfulness
      ? primary
      : primaryContainer;

  Color get onSmsBubble => iMessageBubble == primary ? onPrimaryContainer : onPrimary;

  Color bubble(BuildContext context, bool iMessage) => iMessage
      ? (context.theme.extensions[BubbleColors] as BubbleColors?)?.iMessageBubbleColor ?? iMessageBubble
      : (context.theme.extensions[BubbleColors] as BubbleColors?)?.smsBubbleColor ?? smsBubble;

  Color onBubble(BuildContext context, bool iMessage) => iMessage
      ? (context.theme.extensions[BubbleColors] as BubbleColors?)?.oniMessageBubbleColor ?? oniMessageBubble
      : (context.theme.extensions[BubbleColors] as BubbleColors?)?.onSmsBubbleColor ?? onSmsBubble;
}

int _colorChannel(double component) => (component * 255.0).round().clamp(0, 255);

extension ColorHelpers on Color {
  Color darkenPercent([double percent = 10]) {
    assert(1 <= percent && percent <= 100);
    var f = 1 - percent / 100;
    return Color.fromARGB(
      _colorChannel(a),
      (_colorChannel(r) * f).round(),
      (_colorChannel(g) * f).round(),
      (_colorChannel(b) * f).round(),
    );
  }

  Color lightenPercent([double percent = 10]) {
    assert(1 <= percent && percent <= 100);
    var p = percent / 100;
    final r8 = _colorChannel(r);
    final g8 = _colorChannel(g);
    final b8 = _colorChannel(b);
    return Color.fromARGB(
      _colorChannel(a),
      r8 + ((255 - r8) * p).round(),
      g8 + ((255 - g8) * p).round(),
      b8 + ((255 - b8) * p).round(),
    );
  }

  Color lightenOrDarken([double percent = 10]) {
    if (percent == 0) return this;
    if (computeDifference(Colors.black) <= 50) {
      return darkenPercent(percent);
    } else {
      return lightenPercent(percent);
    }
  }

  Color oppositeLightenOrDarken([double percent = 10]) {
    if (percent == 0) return this;
    if (computeDifference(Colors.black) <= 50) {
      return lightenPercent(percent);
    } else {
      return darkenPercent(percent);
    }
  }

  Color themeLightenOrDarken(BuildContext context, [double percent = 10]) {
    if (percent == 0) return this;
    if (!ThemeSvc.inDarkMode(context)) {
      return darkenPercent(percent);
    } else {
      return lightenPercent(percent);
    }
  }

  Color themeOpacity(BuildContext context) {
    if (SettingsSvc.settings.windowEffect.value == WindowEffect.disabled) return withValues(alpha: 1.0.obs.value);
    if (!WindowEffects.dependsOnColor()) return withValues(alpha: 0.0.obs.value);
    if (!ThemeSvc.inDarkMode(context)) {
      return withValues(alpha: SettingsSvc.settings.windowEffectCustomOpacityLight.value);
    } else {
      return withValues(alpha: SettingsSvc.settings.windowEffectCustomOpacityDark.value);
    }
  }

  Color darkenAmount([double amount = .1]) {
    assert(amount >= 0 && amount <= 1);
    if (amount == 0) return this;

    final hsl = HSLColor.fromColor(this);
    final hslDark = hsl.withLightness((hsl.lightness - amount).clamp(0.0, 1.0));

    return hslDark.toColor();
  }

  Color lightenAmount([double amount = .1]) {
    assert(amount >= 0 && amount <= 1);

    final hsl = HSLColor.fromColor(this);
    final hslDark = hsl.withLightness((hsl.lightness + amount).clamp(0.0, 1.0));

    return hslDark.toColor();
  }

  double computeDifference(Color? other) {
    if (other == null) return 100;
    final r1 = _colorChannel(r);
    final g1 = _colorChannel(g);
    final b1 = _colorChannel(b);
    final r2 = _colorChannel(other.r);
    final g2 = _colorChannel(other.g);
    final b2 = _colorChannel(other.b);
    final d = sqrt(pow(r2 - r1, 2) + pow(g2 - g1, 2) + pow(b2 - b1, 2));
    return d / sqrt(pow(255, 2) + pow(255, 2) + pow(255, 2)) * 100;
  }
}

extension HSLHelpers on HSLColor {
  /// Get "colorfulness" of a color based on saturation and brightness. Lower
  /// is more "colorful".
  double get colorfulness {
    final sat = saturation - 1;
    final bright = lightness - 0.5;
    return sqrt(sat * sat + bright * bright);
  }
}

extension OppositeBrightness on Brightness {
  Brightness get opposite => this == Brightness.light ? Brightness.dark : Brightness.light;
}

extension SystemUiOverlayStyleHelpers on BuildContext {
  SystemUiOverlayStyle systemUiOverlayStyle({
    Color? systemNavigationBarColor,
    Color statusBarColor = Colors.transparent,
    Brightness? backgroundBrightness,
    Brightness? systemNavigationBarIconBrightness,
    Brightness? statusBarIconBrightness,
  }) {
    return buildSystemUiOverlayStyle(
      surfaceColor: theme.colorScheme.surface,
      immersiveMode: SettingsSvc.settings.immersiveMode.value,
      systemNavigationBarColor: systemNavigationBarColor,
      statusBarColor: statusBarColor,
      backgroundBrightness: backgroundBrightness,
      systemNavigationBarIconBrightness: systemNavigationBarIconBrightness,
      statusBarIconBrightness: statusBarIconBrightness,
    );
  }
}

MaterialColor createMaterialColor(Color color) {
  List<double> strengths = <double>[.05];
  Map<int, Color> swatch = <int, Color>{};
  final int r = _colorChannel(color.r), g = _colorChannel(color.g), b = _colorChannel(color.b);

  for (int i = 1; i < 10; i++) {
    strengths.add(0.1 * i);
  }
  for (double strength in strengths) {
    final double ds = 0.5 - strength;
    swatch[(strength * 1000).round()] = Color.fromRGBO(
      r + ((ds < 0 ? r : (255 - r)) * ds).round(),
      g + ((ds < 0 ? g : (255 - g)) * ds).round(),
      b + ((ds < 0 ? b : (255 - b)) * ds).round(),
      1,
    );
  }
  return MaterialColor(color.toARGB32(), swatch);
}

List<Color> toColorGradient(String? str) {
  if (isNullOrEmpty(str)) return [HexColor("686868"), HexColor("928E8E")];

  int total = 0;
  for (int i = 0; i < (str ?? "").length; i++) {
    total += str!.codeUnitAt(i);
  }

  Random random = Random(total);
  int seed = random.nextInt(7);

  // These are my arbitrary weights. It's based on what I found
  // to be a good amount of each color
  if (seed == 0) {
    return [HexColor("fd678d"), HexColor("ff8aa8")]; // Pink
  } else if (seed == 1) {
    return [HexColor("6bcff6"), HexColor("94ddfd")]; // Blue
  } else if (seed == 2) {
    return [HexColor("fea21c"), HexColor("feb854")]; // Orange
  } else if (seed == 3) {
    return [HexColor("5ede79"), HexColor("8de798")]; // Green
  } else if (seed == 4) {
    return [HexColor("ffca1c"), HexColor("fcd752")]; // Yellow
  } else if (seed == 5) {
    return [HexColor("ff534d"), HexColor("fd726a")]; // Red
  } else {
    return [HexColor("a78df3"), HexColor("bcabfc")]; // Purple
  }
}
