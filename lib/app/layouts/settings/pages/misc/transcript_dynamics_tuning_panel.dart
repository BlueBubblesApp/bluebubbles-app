import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_dynamics.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/settings_widgets.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// TEMPORARY Developer Tools page for the conversation list's scroll give ([TranscriptDynamics], iOS skin): adjust
/// each value, go back to a chat and scroll. Values aren't saved. Delete with [TranscriptDynamicsTuning] once the
/// right values are in the code.
class TranscriptDynamicsTuningPanel extends StatefulWidget {
  const TranscriptDynamicsTuningPanel({super.key});

  @override
  State<TranscriptDynamicsTuningPanel> createState() => _TranscriptDynamicsTuningPanelState();
}

class _TranscriptDynamicsTuningPanelState extends State<TranscriptDynamicsTuningPanel> with ThemeHelpers {

  Widget _slider({
    required String title,
    required String subtitle,
    required RxDouble value,
    required double min,
    required double max,
    required int divisions,
    required String Function(double) format,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsTile(title: title, subtitle: subtitle, isThreeLine: true),
        Obx(() => SettingsSlider(
              startingVal: value.value,
              update: (val) => value.value = val,
              formatValue: format,
              min: min,
              max: max,
              divisions: divisions,
            )),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: "Scroll Jiggle",
      initialHeader: "Scroll Jiggle (iOS skin)",
      iosSubtitle: iosSubtitle,
      materialSubtitle: materialSubtitle,
      tileColor: tileColor,
      headerColor: headerColor,
      bodySlivers: [
        SliverList(
          delegate: SliverChildListDelegate(
            <Widget>[
              SettingsSection(backgroundColor: tileColor, children: [
                Obx(() => SettingsSwitch(
                      title: "Enabled",
                      subtitle: "Rows lag behind the scroll and settle back, like native Messages. Values here "
                          "aren't saved and reset when the app restarts. Reduce Motion and High Performance Mode "
                          "still turn it off.",
                      isThreeLine: true,
                      initialVal: TranscriptDynamicsTuning.enabled.value,
                      onChanged: (val) => TranscriptDynamicsTuning.enabled.value = val,
                      backgroundColor: tileColor,
                    )),
              ]),
              SettingsHeader(iosSubtitle: iosSubtitle, materialSubtitle: materialSubtitle, text: "Strength"),
              SettingsSection(backgroundColor: tileColor, children: [
                _slider(
                  title: "Lag per screen",
                  subtitle: "How far rows trail the scroll for each screen they are from your finger, in frames of "
                      "movement. Higher is looser.",
                  value: TranscriptDynamicsTuning.lagPerScreen,
                  min: 0,
                  max: 10,
                  divisions: 40,
                  format: (v) => v.toStringAsFixed(2),
                ),
                _slider(
                  title: "Max lag",
                  subtitle: "Rows far from your finger never trail by more than this many frames of movement.",
                  value: TranscriptDynamicsTuning.maxLag,
                  min: 0.5,
                  max: 8,
                  divisions: 30,
                  format: (v) => v.toStringAsFixed(2),
                ),
                _slider(
                  title: "Max offset",
                  subtitle: "No row is ever more than this many pixels from where it belongs.",
                  value: TranscriptDynamicsTuning.maxOffset,
                  min: 5,
                  max: 100,
                  divisions: 19,
                  format: (v) => "${v.round()} px",
                ),
                _slider(
                  title: "Fast scroll cutoff",
                  subtitle: "Scroll steps faster than this don't add lag (rows keep settling and lag again as the "
                      "scroll slows).",
                  value: TranscriptDynamicsTuning.fastVelocity,
                  min: 1000,
                  max: 12000,
                  divisions: 22,
                  format: (v) => "${v.round()} px/s",
                ),
              ]),
              SettingsSection(backgroundColor: tileColor, children: [
                SettingsTile(
                  title: "Reset to Defaults",
                  subtitle: "Lag ${TranscriptDynamicsTuning.defaultLagPerScreen} per screen, max lag "
                      "${TranscriptDynamicsTuning.defaultMaxLag}, max offset "
                      "${TranscriptDynamicsTuning.defaultMaxOffset.round()} px, cutoff "
                      "${TranscriptDynamicsTuning.defaultFastVelocity.round()} px/s",
                  leading: const SettingsLeadingIcon(
                    iosIcon: CupertinoIcons.arrow_counterclockwise,
                    materialIcon: Icons.restore,
                    containerColor: Colors.grey,
                  ),
                  onTap: TranscriptDynamicsTuning.reset,
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}
