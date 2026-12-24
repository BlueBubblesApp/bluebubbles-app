import 'package:bluebubbles/app/layouts/settings/widgets/settings_widgets.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// The opt-in control, kept independent of service initialization for UI tests.
class CatalinaVideoCompatibilityTile extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color? backgroundColor;

  const CatalinaVideoCompatibilityTile({super.key, required this.value, required this.onChanged, this.backgroundColor});

  @override
  Widget build(BuildContext context) => SettingsSwitch(
    initialVal: value,
    onChanged: onChanged,
    title: 'Catalina Video Color Compatibility',
    subtitle:
        'For videos that fail to send through a Catalina server. '
        'Normalizes a known H.264 color-tag combination without re-encoding. '
        'Requires FFmpeg and FFprobe on PATH; original files are unchanged.',
    backgroundColor: backgroundColor,
    leading: const SettingsLeadingIcon(
      iosIcon: CupertinoIcons.film,
      materialIcon: Icons.video_file_outlined,
      containerColor: Colors.deepPurple,
    ),
  );
}
