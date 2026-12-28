import 'dart:convert';

import 'package:bluebubbles/helpers/ui/theme_helpers.dart' show BubbleColors, BubbleText;
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class ThemeStruct {
  int? id;
  String name;
  bool gradientBg;
  String? googleFont;
  ThemeData data;

  ThemeStruct({
    this.id,
    required this.name,
    this.gradientBg = false,
    String? googleFont = 'Default',
    ThemeData? themeData,
  }) : googleFont = (googleFont != null && googleFont.isEmpty) ? 'Default' : googleFont,
       data = themeData ?? defaultLightThemeData;

  static final ThemeData defaultLightThemeData = () {
    final base = FlexColorScheme(
      textTheme: Typography.englishLike2021.merge(Typography.blackMountainView),
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.blue,
        surface: Colors.white,
        error: Colors.red,
        brightness: Brightness.light,
      ),
      useMaterial3: true,
    ).toTheme;
    return base.copyWith(
      splashFactory: InkSparkle.splashFactory,
      colorScheme: base.colorScheme.copyWith(surface: Colors.white, surfaceContainerHighest: const Color(0xFFF2F2F6)),
      extensions: [
        const BubbleColors(
          iMessageBubbleColor: Color(0xFF1982FC),
          oniMessageBubbleColor: Colors.white,
          smsBubbleColor: Color(0xFF43CC47),
          onSmsBubbleColor: Colors.white,
          receivedBubbleColor: Color(0xFFE9E9EA),
          onReceivedBubbleColor: Colors.black,
        ),
        BubbleText(
          bubbleText: Typography.englishLike2021.bodyMedium!.copyWith(
            fontSize: defaultTextSizes["bubbleText"],
            height: Typography.englishLike2021.bodyMedium!.height! * 0.85,
          ),
        ),
      ],
    );
  }();

  String get dbThemeData => themeDataToJson(data, googleFont: googleFont);

  set dbThemeData(String str) {
    data = themeDataFromJson(str);
  }

  static String themeDataToJson(ThemeData data, {String? googleFont}) {
    return jsonEncode(_themeDataToMap(data, googleFont: googleFont));
  }

  static ThemeData themeDataFromJson(String str) {
    final map = jsonDecode(str) as Map<String, dynamic>;
    return _themeDataFromMap(map);
  }

  static Map<String, dynamic> _themeDataToMap(ThemeData data, {String? googleFont}) {
    final bubbleColors = data.extensions[BubbleColors] as BubbleColors?;
    final bubbleText = data.extensions[BubbleText] as BubbleText?;
    // FontWeight.index is intentionally preserved for backwards compatibility with
    // persisted theme JSON (deserialized via FontWeight.values[...]).
    return {
      "textTheme": {
        "font": googleFont,
        "titleLarge": {
          "color": data.textTheme.titleLarge!.color!.toARGB32(),
          // ignore: deprecated_member_use
          "fontWeight": data.textTheme.titleLarge!.fontWeight!.index,
          "fontSize": data.textTheme.titleLarge!.fontSize,
        },
        "bodyLarge": {
          "color": data.textTheme.bodyLarge!.color!.toARGB32(),
          // ignore: deprecated_member_use
          "fontWeight": data.textTheme.bodyLarge!.fontWeight!.index,
          "fontSize": data.textTheme.bodyLarge!.fontSize,
        },
        "bodyMedium": {
          "color": data.textTheme.bodyMedium!.color!.toARGB32(),
          // ignore: deprecated_member_use
          "fontWeight": data.textTheme.bodyMedium!.fontWeight!.index,
          "fontSize": data.textTheme.bodyMedium!.fontSize,
        },
        "bodySmall": {
          "color": data.textTheme.bodySmall!.color!.toARGB32(),
          // ignore: deprecated_member_use
          "fontWeight": data.textTheme.bodySmall!.fontWeight!.index,
          "fontSize": data.textTheme.bodySmall!.fontSize,
        },
        "labelLarge": {
          "color": data.textTheme.labelLarge!.color!.toARGB32(),
          // ignore: deprecated_member_use
          "fontWeight": data.textTheme.labelLarge!.fontWeight!.index,
          "fontSize": data.textTheme.labelLarge!.fontSize,
        },
        "labelSmall": {
          "color": data.textTheme.labelSmall!.color!.toARGB32(),
          // ignore: deprecated_member_use
          "fontWeight": data.textTheme.labelSmall!.fontWeight!.index,
          "fontSize": data.textTheme.labelSmall!.fontSize,
        },
        "bubbleText": {"fontSize": bubbleText?.bubbleText.fontSize ?? defaultTextSizes["bubbleText"]},
      },
      "colorScheme": {
        "primary": data.colorScheme.primary.toARGB32(),
        "onPrimary": data.colorScheme.onPrimary.toARGB32(),
        "primaryContainer": data.colorScheme.primaryContainer.toARGB32(),
        "onPrimaryContainer": data.colorScheme.onPrimaryContainer.toARGB32(),
        "secondary": data.colorScheme.secondary.toARGB32(),
        "onSecondary": data.colorScheme.onSecondary.toARGB32(),
        "secondaryContainer": data.colorScheme.secondaryContainer.toARGB32(),
        "onSecondaryContainer": data.colorScheme.onSecondaryContainer.toARGB32(),
        "tertiary": data.colorScheme.tertiary.toARGB32(),
        "onTertiary": data.colorScheme.onTertiary.toARGB32(),
        "tertiaryContainer": data.colorScheme.tertiaryContainer.toARGB32(),
        "onTertiaryContainer": data.colorScheme.onTertiaryContainer.toARGB32(),
        "error": data.colorScheme.error.toARGB32(),
        "onError": data.colorScheme.onError.toARGB32(),
        "errorContainer": data.colorScheme.errorContainer.toARGB32(),
        "onErrorContainer": data.colorScheme.onErrorContainer.toARGB32(),
        // "background" kept as compat stub for older app versions reading this JSON
        "background": data.colorScheme.surface.toARGB32(),
        "onBackground": data.colorScheme.onSurface.toARGB32(),
        "surface": data.colorScheme.surface.toARGB32(),
        "onSurface": data.colorScheme.onSurface.toARGB32(),
        // ignore: deprecated_member_use
        "surfaceVariant": data.colorScheme.surfaceVariant.toARGB32(),
        "onSurfaceVariant": data.colorScheme.onSurfaceVariant.toARGB32(),
        "outline": data.colorScheme.outline.toARGB32(),
        "shadow": data.colorScheme.shadow.toARGB32(),
        "inverseSurface": data.colorScheme.inverseSurface.toARGB32(),
        "onInverseSurface": data.colorScheme.onInverseSurface.toARGB32(),
        "inversePrimary": data.colorScheme.inversePrimary.toARGB32(),
        "surfaceContainerHighest": data.colorScheme.surfaceContainerHighest.toARGB32(),
        "iMessageBubble": bubbleColors?.iMessageBubbleColor?.toARGB32(),
        "oniMessageBubble": bubbleColors?.oniMessageBubbleColor?.toARGB32(),
        "smsBubble": bubbleColors?.smsBubbleColor?.toARGB32(),
        "onSmsBubble": bubbleColors?.onSmsBubbleColor?.toARGB32(),
        "receivedBubble": bubbleColors?.receivedBubbleColor?.toARGB32(),
        "onReceivedBubble": bubbleColors?.onReceivedBubbleColor?.toARGB32(),
        "brightness": data.colorScheme.brightness.index,
      },
    };
  }

  static ThemeData _themeDataFromMap(Map<String, dynamic> map) {
    final colorSchemeMap = map["colorScheme"] as Map<String, dynamic>;
    final textThemeMap = map["textTheme"] as Map<String, dynamic>;
    final brightness = Brightness.values[colorSchemeMap["brightness"] as int];
    final fontName = textThemeMap["font"] as String?;
    final font =
        (fontName != null ? GoogleFonts.asMap()[fontName] : null) ??
        ({
          TextStyle? textStyle,
          Color? color,
          Color? backgroundColor,
          double? fontSize,
          FontWeight? fontWeight,
          FontStyle? fontStyle,
          double? letterSpacing,
          double? wordSpacing,
          TextBaseline? textBaseline,
          double? height,
          Locale? locale,
          Paint? foreground,
          Paint? background,
          List<Shadow>? shadows,
          List<FontFeature>? fontFeatures,
          TextDecoration? decoration,
          Color? decorationColor,
          TextDecorationStyle? decorationStyle,
          double? decorationThickness,
        }) {
          return textStyle!;
        };
    final typography = brightness == Brightness.light
        ? Typography.englishLike2021.merge(Typography.blackMountainView)
        : Typography.englishLike2021.merge(Typography.whiteMountainView);
    final baseFlexTheme = FlexColorScheme(
      textTheme: typography.copyWith(
        titleLarge: font(
          textStyle: typography.titleLarge!
              .copyWith(
                color: Color(textThemeMap["titleLarge"]["color"] as int),
                fontWeight: FontWeight.values[textThemeMap["titleLarge"]["fontWeight"] as int],
                fontSize: (textThemeMap["titleLarge"]["fontSize"] as num?)?.toDouble(),
              )
              .apply(letterSpacingFactor: 0),
        ),
        bodyLarge: font(
          textStyle: typography.bodyLarge!
              .copyWith(
                color: Color(textThemeMap["bodyLarge"]["color"] as int),
                fontWeight: FontWeight.values[textThemeMap["bodyLarge"]["fontWeight"] as int],
                fontSize: (textThemeMap["bodyLarge"]["fontSize"] as num?)?.toDouble(),
              )
              .apply(letterSpacingFactor: 0),
        ),
        bodyMedium: font(
          textStyle: typography.bodyMedium!
              .copyWith(
                color: Color(textThemeMap["bodyMedium"]["color"] as int),
                fontWeight: FontWeight.values[textThemeMap["bodyMedium"]["fontWeight"] as int],
                fontSize: (textThemeMap["bodyMedium"]["fontSize"] as num?)?.toDouble(),
              )
              .apply(letterSpacingFactor: 0),
        ),
        bodySmall: font(
          textStyle: typography.bodySmall!
              .copyWith(
                color: Color(textThemeMap["bodySmall"]["color"] as int),
                fontWeight: FontWeight.values[textThemeMap["bodySmall"]["fontWeight"] as int],
                fontSize: (textThemeMap["bodySmall"]["fontSize"] as num?)?.toDouble(),
              )
              .apply(letterSpacingFactor: 0),
        ),
        labelLarge: font(
          textStyle: typography.labelLarge!
              .copyWith(
                color: Color(textThemeMap["labelLarge"]["color"] as int),
                fontWeight: FontWeight.values[textThemeMap["labelLarge"]["fontWeight"] as int],
                fontSize: (textThemeMap["labelLarge"]["fontSize"] as num?)?.toDouble(),
              )
              .apply(letterSpacingFactor: 0),
        ),
        labelSmall: font(
          textStyle: typography.labelSmall!
              .copyWith(
                color: Color(textThemeMap["labelSmall"]["color"] as int),
                fontWeight: FontWeight.values[textThemeMap["labelSmall"]["fontWeight"] as int],
                fontSize: (textThemeMap["labelSmall"]["fontSize"] as num?)?.toDouble(),
              )
              .apply(letterSpacingFactor: 0),
        ),
        // these are not themeable and only used to override the font family
        displayLarge: font(textStyle: typography.displayLarge),
        displayMedium: font(textStyle: typography.displayMedium),
        displaySmall: font(textStyle: typography.displaySmall),
        headlineLarge: font(textStyle: typography.headlineLarge),
        headlineMedium: font(textStyle: typography.headlineMedium),
        headlineSmall: font(textStyle: typography.headlineSmall),
        titleMedium: font(textStyle: typography.titleMedium),
        titleSmall: font(textStyle: typography.titleSmall),
        labelMedium: font(textStyle: typography.labelMedium),
      ),
      colorScheme: ColorScheme(
        primary: Color(colorSchemeMap["primary"] as int),
        onPrimary: Color(colorSchemeMap["onPrimary"] as int),
        primaryContainer: Color(colorSchemeMap["primaryContainer"] as int),
        onPrimaryContainer: Color(colorSchemeMap["onPrimaryContainer"] as int),
        secondary: Color(colorSchemeMap["secondary"] as int),
        onSecondary: Color(colorSchemeMap["onSecondary"] as int),
        secondaryContainer: Color(colorSchemeMap["secondaryContainer"] as int),
        onSecondaryContainer: Color(colorSchemeMap["onSecondaryContainer"] as int),
        tertiary: Color(colorSchemeMap["tertiary"] as int),
        onTertiary: Color(colorSchemeMap["onTertiary"] as int),
        tertiaryContainer: Color(colorSchemeMap["tertiaryContainer"] as int),
        onTertiaryContainer: Color(colorSchemeMap["onTertiaryContainer"] as int),
        error: Color(colorSchemeMap["error"] as int),
        onError: Color(colorSchemeMap["onError"] as int),
        errorContainer: Color(colorSchemeMap["errorContainer"] as int),
        onErrorContainer: Color(colorSchemeMap["onErrorContainer"] as int),
        surface: Color((colorSchemeMap["surface"] ?? colorSchemeMap["background"]) as int),
        onSurface: Color((colorSchemeMap["onSurface"] ?? colorSchemeMap["onBackground"]) as int),
        // ignore: deprecated_member_use
        surfaceVariant: Color(colorSchemeMap["surfaceVariant"] as int),
        onSurfaceVariant: Color(colorSchemeMap["onSurfaceVariant"] as int),
        outline: Color(colorSchemeMap["outline"] as int),
        shadow: Color(colorSchemeMap["shadow"] as int),
        inverseSurface: Color(colorSchemeMap["inverseSurface"] as int),
        onInverseSurface: Color(colorSchemeMap["onInverseSurface"] as int),
        inversePrimary: Color(colorSchemeMap["inversePrimary"] as int),
        brightness: brightness,
      ),
      useMaterial3: true,
    ).toTheme;
    final baseTheme = colorSchemeMap["surfaceContainerHighest"] != null
        ? baseFlexTheme.copyWith(
            colorScheme: baseFlexTheme.colorScheme.copyWith(
              surfaceContainerHighest: Color(colorSchemeMap["surfaceContainerHighest"] as int),
            ),
          )
        : baseFlexTheme;
    return baseTheme.copyWith(
      splashFactory: InkSparkle.splashFactory,
      extensions: [
        BubbleColors(
          iMessageBubbleColor: colorSchemeMap["iMessageBubble"] == null
              ? null
              : Color(colorSchemeMap["iMessageBubble"] as int),
          oniMessageBubbleColor: colorSchemeMap["oniMessageBubble"] == null
              ? null
              : Color(colorSchemeMap["oniMessageBubble"] as int),
          smsBubbleColor: colorSchemeMap["smsBubble"] == null ? null : Color(colorSchemeMap["smsBubble"] as int),
          onSmsBubbleColor: colorSchemeMap["onSmsBubble"] == null ? null : Color(colorSchemeMap["onSmsBubble"] as int),
          receivedBubbleColor: colorSchemeMap["receivedBubble"] == null
              ? null
              : Color(colorSchemeMap["receivedBubble"] as int),
          onReceivedBubbleColor: colorSchemeMap["onReceivedBubble"] == null
              ? null
              : Color(colorSchemeMap["onReceivedBubble"] as int),
        ),
        BubbleText(
          bubbleText: font(
            textStyle: typography.bodyMedium!
                .copyWith(
                  color: Color(textThemeMap["bodyMedium"]["color"] as int),
                  fontWeight: FontWeight.values[textThemeMap["bodyMedium"]["fontWeight"] as int],
                  fontSize: (textThemeMap["bubbleText"]?["fontSize"] as num?)?.toDouble() ?? 15,
                  height: typography.bodyMedium!.height! * 0.85,
                )
                .apply(letterSpacingFactor: 0),
          ),
        ),
      ],
    );
  }

  Map<String, dynamic> toMap() => {
    "ROWID": id,
    "name": name,
    "gradientBg": gradientBg ? 1 : 0,
    "data": _themeDataToMap(data, googleFont: googleFont),
  };

  factory ThemeStruct.fromMap(Map<String, dynamic> json) {
    final map = json["data"] as Map<String, dynamic>;
    final textThemeMap = map["textTheme"] as Map<String, dynamic>;
    final hasFontKey = textThemeMap.containsKey("font");
    final fontValue = hasFontKey ? textThemeMap["font"] as String? : (json["googleFont"] as String? ?? 'Default');
    return ThemeStruct(
      id: (json["ROWID"] ?? json["id"]) as int?,
      name: json["name"] as String,
      gradientBg: json["gradientBg"] == 1 || json["gradientBg"] == true,
      googleFont: fontValue,
      themeData: _themeDataFromMap(map),
    );
  }

  ThemeStruct copyWith({int? id, String? name, bool? gradientBg, String? googleFont, ThemeData? data}) {
    return ThemeStruct(
      id: id ?? this.id,
      name: name ?? this.name,
      gradientBg: gradientBg ?? this.gradientBg,
      googleFont: googleFont ?? this.googleFont,
      themeData: data ?? this.data,
    );
  }

  /// Returns descriptions for each used color item.
  static Map<String, String> get colorDescriptions => {
    "primary":
        "primary is used everywhere as the main colored element. You will see this on buttons, sliders, chips, switches, etc.",
    "onPrimary":
        "onPrimary is used for any text or icon that is on top of a primary colored element.\n\nNote: iMessage bubble colors are decided between primary / primaryContainer, whichever is more 'colorful' based on saturation and luminance. SMS bubble colors are the opposite.",
    "primaryContainer": "primaryContainer is used as a fill color for containers, buttons, and switches.",
    "onPrimaryContainer":
        "onPrimaryContainer is used for any text or icon that is on top of a primaryContainer colored elemnent.\n\nNote: iMessage bubble colors are decided between primary / primaryContainer, whichever is more 'colorful' based on saturation and luminance. SMS bubble colors are the opposite.",
    "secondary":
        "secondary is used everywhere as an accent element. Find this on buttons that we want to draw your attention to.",
    "onSecondary": "onSecondary is used for any text or icon that is on top of a secondary colored element.",
    "tertiaryContainer": "tertiaryContainer is used on pinned chats to depict mute / unmute status.",
    "onTertiaryContainer":
        "onTertiaryContainer is used for any text or icon that is on top of a tertiaryContainer colored element.",
    "error":
        "error is used for any element that indicates an error, for example the error icon next to a failed message.",
    "onError": "onError is used for any text or icon that is on top of an error colored element.",
    "errorContainer": "errorContainer is used on desktop as the hover color for the X button.",
    "onErrorContainer": "onErrorContainer is used on desktop as the icon color for the X button.",
    "surface": "surface is the main background color of the app.",
    "onSurface": "onSurface is used for any text or icon that is on top of a surface colored element.",
    "surfaceVariant":
        "surfaceVariant is an alternate background color of the app. It is also used as the divider color between tiles in settings.",
    "onSurfaceVariant":
        "onSurfaceVariant is used for any text or icon that is on top of a surfaceVariant colored element.\n\nNote: We use an algorithm internally to determine whether surface or surfaceVariant will be more visible on the background color.",
    "inverseSurface":
        "inverseSurface is an attention-grabbing background color. We use this on snackbars / toast messages.",
    "onInverseSurface":
        "onInverseSurface is used for any text or icon that is on top of an inverseSurface colored element.",
    "smsBubble": "smsBubble is used for the background color of sent SMS / Text Forwarding messages.",
    "onSmsBubble": "onSmsBubble is used for any text or icon that is on top of a smsBubble colored element.",
    // the following get their own customization card, rather than
    // being paired like the above
    "outline": "outline is used for most outlined elements, as well as most small label-style text.",
  };

  /// Returns the current text sizes for a theme.
  Map<String, double> get textSizes => {
    "titleLarge": data.textTheme.titleLarge!.fontSize!,
    "bodyLarge": data.textTheme.bodyLarge!.fontSize!,
    "bodyMedium": data.textTheme.bodyMedium!.fontSize!,
    "bodySmall": data.textTheme.bodySmall!.fontSize!,
    "labelLarge": data.textTheme.labelLarge!.fontSize!,
    "labelSmall": data.textTheme.labelSmall!.fontSize!,
    "bubbleText": (data.extensions[BubbleText] as BubbleText?)?.bubbleText.fontSize ?? defaultTextSizes["bubbleText"]!,
  };

  /// Returns the default text sizes.
  static Map<String, double> get defaultTextSizes => {
    "titleLarge": 22, // M3 default
    "bodyLarge": 16, // M3 default
    "bodyMedium": 14, // M3 default
    "bodySmall": 12, // M3 default
    "labelLarge": 14, // M3 default
    "labelSmall": 11, // M3 default
    "bubbleText": 15, // custom default
  };

  @override
  bool operator ==(Object other) => other is ThemeStruct && name == other.name;

  @override
  int get hashCode => name.hashCode;
}
