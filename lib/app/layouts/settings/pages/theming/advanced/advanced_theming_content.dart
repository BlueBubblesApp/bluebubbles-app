import 'dart:async';

import 'package:animated_size_and_fade/animated_size_and_fade.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/app/layouts/settings/dialogs/create_new_theme_dialog.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/advanced_theming_tile.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/settings_widgets.dart';
import 'package:bluebubbles/app/wrappers/theme_switcher.dart';
import 'package:bluebubbles/app/wrappers/scrollbar_wrapper.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

class AdvancedThemingContent extends StatefulWidget {
  const AdvancedThemingContent({super.key, required this.isDarkMode, required this.controller});
  final bool isDarkMode;
  final StreamController controller;

  @override
  State<AdvancedThemingContent> createState() => _AdvancedThemingContentState();
}

class _AdvancedThemingContentState extends State<AdvancedThemingContent> with ThemeHelpers {
  late ThemeStruct currentTheme;
  List<ThemeStruct> allThemes = [];
  final RxBool editable = false.obs;
  final RxDouble master = 1.0.obs;
  final Rxn<ThemeData> oldData = Rxn<ThemeData>();
  final _controller = ScrollController();

  // Music Theme is driven by Android's media notification listener, which non-Android platforms don't have.
  static bool _selectable(ThemeStruct t) => Capabilities.isAndroid || !t.name.startsWith("Music Theme");

  @override
  void initState() {
    super.initState();
    if (widget.isDarkMode) {
      currentTheme = ThemeSvc.getDarkTheme();
    } else {
      currentTheme = ThemeSvc.getLightTheme();
    }
    allThemes = ThemeSvc.getThemes();
    editable.value = !ThemesService.isPresetThemeName(currentTheme.name);

    widget.controller.stream.listen((event) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (dialogContext) => CreateNewThemeDialog(context, widget.isDarkMode, currentTheme, (newTheme) async {
          allThemes.add(newTheme);
          currentTheme = newTheme;
          if (!mounted) return;
          if (widget.isDarkMode) {
            await ThemeSvc.changeTheme(context, dark: currentTheme);
          } else {
            await ThemeSvc.changeTheme(context, light: currentTheme);
          }
        }),
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final length =
        _themeColors(
              currentTheme,
              widget.isDarkMode,
              returnMaterialYou: false,
            ).keys.where((e) => e != "outline").length ~/
            2 +
        1;

    return ScrollbarWrapper(
      controller: _controller,
      child: CustomScrollView(
        controller: _controller,
        physics: ThemeSwitcher.getScrollPhysics(),
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: SettingsSection(
              backgroundColor: tileColor,
              children: [
                SettingsOptions<ThemeStruct>(
                  title: "Selected Theme",
                  initial: currentTheme,
                  clampWidth: false,
                  options: allThemes.where((a) => !a.name.contains("🌙") && !a.name.contains("☀")).toList()
                    ..add(ThemeStruct(name: "Divider1"))
                    ..addAll(
                      allThemes
                          .where((a) => widget.isDarkMode ? a.name.contains("🌙") : a.name.contains("☀"))
                          .where(_selectable),
                    )
                    ..add(ThemeStruct(name: "Divider2"))
                    ..addAll(
                      allThemes
                          .where((a) => !widget.isDarkMode ? a.name.contains("🌙") : a.name.contains("☀"))
                          .where(_selectable),
                    ),
                  textProcessing: (struct) => struct.name.toUpperCase(),
                  secondaryColor: headerColor,
                  useCupertino: false,
                  materialCustomWidgets: (struct) => struct.name.contains("Divider")
                      ? Divider(color: context.theme.colorScheme.outline, thickness: 2, height: 2)
                      : Row(
                          children: [
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: Container(
                                        height: 12,
                                        width: 12,
                                        decoration: BoxDecoration(
                                          color: struct.data.colorScheme.primary,
                                          borderRadius: const BorderRadius.all(Radius.circular(4)),
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: Container(
                                        height: 12,
                                        width: 12,
                                        decoration: BoxDecoration(
                                          color: struct.data.colorScheme.secondary,
                                          borderRadius: const BorderRadius.all(Radius.circular(4)),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: <Widget>[
                                    Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: Container(
                                        height: 12,
                                        width: 12,
                                        decoration: BoxDecoration(
                                          color: struct.data.colorScheme.primaryContainer,
                                          borderRadius: const BorderRadius.all(Radius.circular(4)),
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: Container(
                                        height: 12,
                                        width: 12,
                                        decoration: BoxDecoration(
                                          color: struct.data.colorScheme.tertiary,
                                          borderRadius: const BorderRadius.all(Radius.circular(4)),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(left: 8.0),
                              child: Text(struct.name, style: context.theme.textTheme.bodyLarge),
                            ),
                          ],
                        ),
                  onChanged: (value) async {
                    if (value == null || value.name.contains("Divider")) return;
                    await ThemeSvc.saveTheme(value);

                    final List<String> toSave = [];
                    if (value.name == "Music Theme ☀" || value.name == "Music Theme 🌙") {
                      await MethodChannelSvc.actions.requestNotificationListenerPermission();
                      try {
                        await MethodChannelSvc.actions.startNotificationListener();
                        SettingsSvc.settings.colorsFromMedia.value = true;
                        toSave.add('colorsFromMedia');
                      } catch (e, s) {
                        Logger.error("Failed to start notification listener for music theme", error: e, trace: s);
                        showSnackbar(
                          "Error",
                          "Something went wrong, please ensure you granted the permission correctly!",
                          type: SnackbarType.error,
                        );
                        return;
                      }
                    } else {
                      SettingsSvc.settings.colorsFromMedia.value = false;
                      toSave.add('colorsFromMedia');
                    }

                    if (toSave.isNotEmpty) {
                      await SettingsSvc.settings.saveManyAsync(toSave);
                    }

                    if (value.name == "Music Theme ☀" || value.name == "Music Theme 🌙") {
                      var allThemes = ThemeSvc.getThemes();
                      var currentLight = ThemeSvc.getLightTheme();
                      var currentDark = ThemeSvc.getDarkTheme();
                      await PrefsSvc.theme.setPreviousThemes(
                        lightTheme: currentLight.name,
                        darkTheme: currentDark.name,
                      );
                      if (context.mounted) {
                        await ThemeSvc.changeTheme(
                          context,
                          light: allThemes.firstWhere((element) => element.name == "Music Theme ☀"),
                          dark: allThemes.firstWhere((element) => element.name == "Music Theme 🌙"),
                        );
                      }
                    } else if (currentTheme.name == "Music Theme ☀" || currentTheme.name == "Music Theme 🌙") {
                      if (!widget.isDarkMode) {
                        ThemeStruct previousDark = await ThemeSvc.revertToPreviousDarkTheme();
                        if (context.mounted) {
                          await ThemeSvc.changeTheme(context, light: value, dark: previousDark);
                        }
                      } else {
                        ThemeStruct previousLight = await ThemeSvc.revertToPreviousLightTheme();
                        if (context.mounted) {
                          await ThemeSvc.changeTheme(context, light: previousLight, dark: value);
                        }
                      }
                    } else if (widget.isDarkMode) {
                      if (context.mounted) {
                        await ThemeSvc.changeTheme(context, dark: value);
                      }
                    } else {
                      if (context.mounted) {
                        await ThemeSvc.changeTheme(context, light: value);
                      }
                    }
                    currentTheme = value;
                    editable.value = !ThemesService.isPresetThemeName(currentTheme.name);

                    EventDispatcherSvc.emit('theme-update', null);
                  },
                ),
                SettingsSwitch(
                  onChanged: (bool val) async {
                    currentTheme.gradientBg = val;
                    await ThemeSvc.saveTheme(currentTheme);
                    if (!context.mounted) return;
                    if (widget.isDarkMode) {
                      await ThemeSvc.changeTheme(context, dark: currentTheme);
                    } else {
                      await ThemeSvc.changeTheme(context, light: currentTheme);
                    }
                  },
                  initialVal: currentTheme.gradientBg,
                  title: "Gradient Message View Background",
                  backgroundColor: tileColor,
                  subtitle:
                      "Make the background of the messages view an animated gradient based on the background and primary colors",
                  isThreeLine: true,
                ),
                Obx(
                  () => AnimatedSizeAndFade.showHide(
                    show: editable.value,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          color: tileColor,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 15.0),
                            child: SettingsDivider(color: context.theme.colorScheme.surfaceContainerHighest),
                          ),
                        ),
                        SettingsTile(
                          title: "Generate From Image",
                          subtitle: "Overwrite this theme by generating a color palette from an image",
                          backgroundColor: tileColor,
                          onTap: () async {
                            final res = await FilePicker.pickFile(
                              type: FileType.custom,
                              allowedExtensions: ['png', 'jpg', 'jpeg'],
                            );
                            if (res == null) return;
                            final image = MemoryImage(await res.readAsBytes());
                            final swatch = await ColorScheme.fromImageProvider(
                              provider: image,
                              brightness: widget.isDarkMode ? Brightness.dark : Brightness.light,
                            );
                            oldData.value = currentTheme.data;
                            currentTheme.data = currentTheme.data.copyWith(colorScheme: swatch);
                            await ThemeSvc.saveTheme(currentTheme);
                            if (!context.mounted) return;
                            if (widget.isDarkMode) {
                              await ThemeSvc.changeTheme(context, dark: currentTheme);
                            } else {
                              await ThemeSvc.changeTheme(context, light: currentTheme);
                            }
                          },
                          trailing: oldData.value == null
                              ? null
                              : TextButton(
                                  style: TextButton.styleFrom(backgroundColor: context.theme.colorScheme.secondary),
                                  onPressed: () async {
                                    currentTheme.data = oldData.value!;
                                    oldData.value = null;
                                    await ThemeSvc.saveTheme(currentTheme);
                                    if (!context.mounted) return;
                                    if (widget.isDarkMode) {
                                      await ThemeSvc.changeTheme(context, dark: currentTheme);
                                    } else {
                                      await ThemeSvc.changeTheme(context, light: currentTheme);
                                    }
                                  },
                                  child: Text("UNDO", style: TextStyle(color: context.theme.colorScheme.onSecondary)),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SettingsSubtitle(
                  subtitle:
                      "Tap to edit the base color\nLong press to edit the color for elements displayed on top of the base color\nDouble tap to learn how the colors are used",
                  unlimitedSpace: true,
                ),
                Obx(
                  () => ThemeSvc.isAnyMaterialYouSelected || SettingsSvc.settings.useDesktopAccent.value
                      ? Padding(
                          padding: const EdgeInsets.only(left: 20.0, right: 20.0, bottom: 15.0),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Icon(
                                iOS ? CupertinoIcons.info : Icons.info_outline,
                                size: 20,
                                color: context.theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 20),
                              Expanded(
                                child: Text(
                                  Capabilities.isWindows
                                      ? "Some of these colors are generated from your Windows accent color. Disable using the Windows accent color to view the original theme colors."
                                      : "You have Material You theming enabled, so some or all of these colors may be generated by Monet. Disable Material You to view the original theme colors.",
                                  style: context.theme.textTheme.bodySmall!.copyWith(
                                    color: context.theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.only(top: 20, bottom: 10, left: 15),
            sliver: SliverToBoxAdapter(
              child: Text(
                "COLORS",
                style: context.theme.textTheme.bodyMedium!.copyWith(color: context.theme.colorScheme.outline),
              ),
            ),
          ),
          SliverGrid(
            delegate: SliverChildBuilderDelegate((context, index) {
              final colorEntries = _themeColors(currentTheme, widget.isDarkMode).entries.toList();
              return Obx(
                () => AdvancedThemingTile(
                  currentTheme: currentTheme,
                  colorEntry: AdvancedThemingEntry(
                    primary: colorEntries[index < length - 1 ? index * 2 : colorEntries.length - (length - index)],
                    textColor: index < length - 1 ? colorEntries[index * 2 + 1] : null,
                  ),
                  editable: editable.value,
                ),
              );
            }, childCount: length),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: AppLayout.usesDesktopUi(context) ? (NavigationSvc.width(context) / 150).floor() : 2,
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.only(top: 20, bottom: 10, left: 15),
            sliver: SliverToBoxAdapter(
              child: Text(
                "FONT",
                style: context.theme.textTheme.bodyMedium!.copyWith(color: context.theme.colorScheme.outline),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsSection(
              backgroundColor: tileColor,
              children: [
                SettingsOptions<String>(
                  title: "Selected Font",
                  initial: currentTheme.googleFont ?? 'Default',
                  clampWidth: false,
                  options: ['Default', ...GoogleFonts.asMap().keys],
                  secondaryColor: headerColor,
                  useCupertino: false,
                  textProcessing: (str) => str,
                  onChanged: (value) async {
                    currentTheme.googleFont = value!;
                    final map = currentTheme.toMap();
                    map["data"]["textTheme"]["font"] = value;
                    currentTheme.data = ThemeStruct.fromMap(map).data;
                    await ThemeSvc.saveTheme(currentTheme);
                    if (!context.mounted) return;
                    if (currentTheme.name == PrefsSvc.theme.getSelectedDarkTheme()) {
                      await ThemeSvc.changeTheme(context, dark: currentTheme);
                    } else if (currentTheme.name == PrefsSvc.theme.getSelectedLightTheme()) {
                      await ThemeSvc.changeTheme(context, light: currentTheme);
                    }
                  },
                ),
                const SettingsSubtitle(
                  subtitle:
                      "Font previews are not shown here since each font must be downloaded and saved from the internet. To see what a font looks like, either select it in the dropdown or visit fonts.google.com to view previews for all available fonts.",
                  unlimitedSpace: true,
                ),
              ],
            ),
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              if (index == 0) {
                return Obx(
                  () => SettingsSlider(
                    leading: const Text("master"),
                    startingVal: master.value,
                    leadingMinWidth: context.theme.textTheme.bodyMedium!.fontSize! * 6,
                    update: (double val) {
                      master.value = val;
                      final map = currentTheme.toMap();
                      final keys = currentTheme.textSizes.keys.toList();
                      for (String k in keys) {
                        map["data"]["textTheme"][k]['fontSize'] = ThemeStruct.defaultTextSizes[k]! * val;
                      }
                      currentTheme.data = ThemeStruct.fromMap(map).data;
                    },
                    onChangeEnd: (double val) async {
                      master.value = val;
                      final map = currentTheme.toMap();
                      final keys = currentTheme.textSizes.keys.toList();
                      for (String k in keys) {
                        map["data"]["textTheme"][k]['fontSize'] = ThemeStruct.defaultTextSizes[k]! * val;
                      }
                      currentTheme.data = ThemeStruct.fromMap(map).data;
                      await ThemeSvc.saveTheme(currentTheme);
                      if (!context.mounted) return;
                      if (currentTheme.name == PrefsSvc.theme.getSelectedDarkTheme()) {
                        await ThemeSvc.changeTheme(context, dark: currentTheme);
                      } else if (currentTheme.name == PrefsSvc.theme.getSelectedLightTheme()) {
                        await ThemeSvc.changeTheme(context, light: currentTheme);
                      }
                    },
                    backgroundColor: tileColor,
                    min: 0.5,
                    max: 3,
                    divisions: 30,
                    formatValue: ((double val) => val.toStringAsFixed(2)),
                  ),
                );
              }
              index = index - 1;
              return SettingsSlider(
                leading: Text(currentTheme.textSizes.keys.toList()[index]),
                startingVal:
                    currentTheme.textSizes.values.toList()[index] / ThemeStruct.defaultTextSizes.values.toList()[index],
                leadingMinWidth: context.theme.textTheme.bodyMedium!.fontSize! * 6,
                update: (double val) {
                  final map = currentTheme.toMap();
                  map["data"]["textTheme"][currentTheme.textSizes.keys.toList()[index]]['fontSize'] =
                      ThemeStruct.defaultTextSizes.values.toList()[index] * val;
                  currentTheme.data = ThemeStruct.fromMap(map).data;
                },
                onChangeEnd: (double val) async {
                  final map = currentTheme.toMap();
                  map["data"]["textTheme"][currentTheme.textSizes.keys.toList()[index]]['fontSize'] =
                      ThemeStruct.defaultTextSizes.values.toList()[index] * val;
                  currentTheme.data = ThemeStruct.fromMap(map).data;
                  await ThemeSvc.saveTheme(currentTheme);
                  if (!context.mounted) return;
                  if (currentTheme.name == PrefsSvc.theme.getSelectedDarkTheme()) {
                    await ThemeSvc.changeTheme(context, dark: currentTheme);
                  } else if (currentTheme.name == PrefsSvc.theme.getSelectedLightTheme()) {
                    await ThemeSvc.changeTheme(context, light: currentTheme);
                  }
                },
                backgroundColor: tileColor,
                min: 0.5,
                max: 3,
                divisions: 30,
                formatValue: ((double val) => val.toStringAsFixed(2)),
              );
            }, childCount: currentTheme.textSizes.length + 1),
          ),
          if (!ThemesService.isPresetThemeName(currentTheme.name))
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(10.0),
                child: TextButton(
                  style: TextButton.styleFrom(backgroundColor: context.theme.colorScheme.errorContainer),
                  child: Text("Delete", style: TextStyle(color: context.theme.colorScheme.onErrorContainer)),
                  onPressed: () async {
                    allThemes.removeWhere((element) => element == currentTheme);
                    await ThemeSvc.deleteTheme(currentTheme.name);
                    currentTheme = await (widget.isDarkMode
                        ? ThemeSvc.revertToPreviousDarkTheme()
                        : ThemeSvc.revertToPreviousLightTheme());
                    allThemes = ThemeSvc.getThemes();
                    if (context.mounted) {
                      if (widget.isDarkMode) {
                        await ThemeSvc.changeTheme(context, dark: currentTheme);
                      } else {
                        await ThemeSvc.changeTheme(context, light: currentTheme);
                      }
                    }
                    editable.value = !ThemesService.isPresetThemeName(currentTheme.name);
                  },
                ),
              ),
            ),
          const SliverPadding(padding: EdgeInsets.all(25)),
        ],
      ),
    );
  }
}

Map<String, Color> _themeColors(ThemeStruct theme, bool dark, {bool returnMaterialYou = true}) {
  ThemeData finalData = theme.data;
  if (returnMaterialYou) {
    final tuple = ThemeSvc.getStructsFromData(theme.data, theme.data);
    finalData = dark ? tuple.dark : tuple.light;
  }
  return {
    "primary": finalData.colorScheme.primary,
    "onPrimary": finalData.colorScheme.onPrimary,
    "primaryContainer": finalData.colorScheme.primaryContainer,
    "onPrimaryContainer": finalData.colorScheme.onPrimaryContainer,
    "secondary": finalData.colorScheme.secondary,
    "onSecondary": finalData.colorScheme.onSecondary,
    "tertiaryContainer": finalData.colorScheme.tertiaryContainer,
    "onTertiaryContainer": finalData.colorScheme.onTertiaryContainer,
    "error": finalData.colorScheme.error,
    "onError": finalData.colorScheme.onError,
    "errorContainer": finalData.colorScheme.errorContainer,
    "onErrorContainer": finalData.colorScheme.onErrorContainer,
    "surface": finalData.colorScheme.surface,
    "onSurface": finalData.colorScheme.onSurface,
    // ignore: deprecated_member_use
    "surfaceVariant": finalData.colorScheme.surfaceVariant,
    "onSurfaceVariant": finalData.colorScheme.onSurfaceVariant,
    "inverseSurface": finalData.colorScheme.inverseSurface,
    "onInverseSurface": finalData.colorScheme.onInverseSurface,
    "smsBubble": (finalData.extensions[BubbleColors] as BubbleColors?)?.smsBubbleColor ?? HexColor("43CC47"),
    "onSmsBubble": (finalData.extensions[BubbleColors] as BubbleColors?)?.onSmsBubbleColor ?? Colors.white,
    "outline": finalData.colorScheme.outline,
  };
}
