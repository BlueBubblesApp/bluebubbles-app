import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class NotificationSettingsDialog extends StatelessWidget {
  const NotificationSettingsDialog(this.chat, this.updateParent, {super.key});
  final Chat chat;
  final VoidCallback updateParent;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text("Chat-Specific Settings", style: context.theme.textTheme.titleLarge),
      content: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ListTile(
            mouseCursor: MouseCursor.defer,
            title: Text(chat.isMuted ? "Unmute" : "Mute", style: context.theme.textTheme.bodyLarge),
            subtitle: Text(
              "Completely ${chat.isMuted ? "unmute" : "mute"} this chat",
              style: context.theme.textTheme.bodySmall!.copyWith(color: context.theme.colorScheme.onSurfaceVariant),
            ),
            onTap: () async {
              Navigator.of(context, rootNavigator: true).pop();
              await ChatsSvc.setChatMuted(chat, !chat.isMuted);
              updateParent.call();
              EventDispatcherSvc.emit("refresh", null);
            },
          ),
          if (chat.isGroup)
            ListTile(
              mouseCursor: MouseCursor.defer,
              title: Text("Mute Individuals", style: context.theme.textTheme.bodyLarge),
              subtitle: Text(
                "Mute certain individuals in this chat",
                style: context.theme.textTheme.bodySmall!.copyWith(color: context.theme.colorScheme.onSurfaceVariant),
              ),
              onTap: () async {
                Navigator.of(context, rootNavigator: true).pop();
                final people = chat.people;
                List<String?> names = people.map((e) => e.displayName).toList();
                List<String> existing = chat.muteArgs?.split(",") ?? [];
                showDialog(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text("Mute Individuals", style: context.theme.textTheme.titleLarge),
                    backgroundColor: context.theme.colorScheme.surfaceContainerHighest,
                    content: SingleChildScrollView(
                      child: SizedBox(
                        width: double.maxFinite,
                        child: StatefulBuilder(
                          builder: (context, setState) {
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.all(8.0),
                                  child: Text("Select the individuals you would like to mute"),
                                ),
                                ConstrainedBox(
                                  constraints: BoxConstraints(maxHeight: context.mediaQuery.size.height * 0.4),
                                  child: ListView.builder(
                                    shrinkWrap: true,
                                    itemCount: people.length,
                                    findChildIndexCallback: (key) =>
                                        findChildIndexByKey(people, key, (item) => item.address),
                                    itemBuilder: (context, index) {
                                      return CheckboxListTile(
                                        key: ValueKey(people[index].address),
                                        value: existing.contains(people[index].address),
                                        onChanged: (val) {
                                          setState(() {
                                            if (val!) {
                                              existing.add(people[index].address);
                                            } else {
                                              existing.removeWhere((element) => element == people[index].address);
                                            }
                                          });
                                        },
                                        activeColor: context.theme.colorScheme.primary,
                                        title: Text(
                                          names[index] ?? people[index].address,
                                          style: context.theme.textTheme.bodyLarge,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    actions: [
                      TextButton(
                        child: Text(
                          "OK",
                          style: context.theme.textTheme.bodyLarge!.copyWith(color: context.theme.colorScheme.primary),
                        ),
                        onPressed: () {
                          if (existing.isEmpty) {
                            showSnackbar("Error", "Please select at least one person!", type: SnackbarType.error);
                            return;
                          }
                          ChatsSvc.setChatMuted(chat, false);
                          chat.muteType = ChatMuteType.muteIndividuals.key;
                          chat.muteArgs = existing.join(",");
                          Navigator.of(context, rootNavigator: true).pop();
                          ChatRepo.upsertChat(chat, updateFields: const {ChatUpdateField.muteType, ChatUpdateField.muteArgs});
                          updateParent.call();
                          EventDispatcherSvc.emit("refresh", null);
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ListTile(
            mouseCursor: MouseCursor.defer,
            title: Text(
              chat.parsedMuteType == ChatMuteType.temporaryMute && shouldMuteDateTime(chat.muteArgs)
                  ? "Delete Temporary Mute"
                  : "Temporary Mute",
              style: context.theme.textTheme.bodyLarge,
            ),
            subtitle: Text(
              chat.parsedMuteType == ChatMuteType.temporaryMute && shouldMuteDateTime(chat.muteArgs)
                  ? ""
                  : "Mute this chat temporarily",
              style: context.theme.textTheme.bodySmall!.copyWith(color: context.theme.colorScheme.onSurfaceVariant),
            ),
            onTap: () async {
              if (shouldMuteDateTime(chat.muteArgs)) {
                chat.muteType = null;
                chat.muteArgs = null;
                ChatRepo.upsertChat(chat, updateFields: const {ChatUpdateField.muteType, ChatUpdateField.muteArgs});
              } else {
                final rootNavigator = Navigator.of(context, rootNavigator: true);
                final messageDate = await showDatePicker(
                  context: context,
                  initialDate: DateTime.now().toLocal(),
                  firstDate: DateTime.now().toLocal(),
                  lastDate: DateTime.now().toLocal().add(const Duration(days: 365)),
                  initialEntryMode: Capabilities.prefersDesktopInteractions
                      ? DatePickerEntryMode.input
                      : DatePickerEntryMode.calendar,
                );
                if (messageDate != null && context.mounted) {
                  final messageTime = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.now(),
                    initialEntryMode: Capabilities.prefersDesktopInteractions
                        ? TimePickerEntryMode.input
                        : TimePickerEntryMode.dial,
                  );
                  if (messageTime != null) {
                    final finalDate = DateTime(
                      messageDate.year,
                      messageDate.month,
                      messageDate.day,
                      messageTime.hour,
                      messageTime.minute,
                    );
                    ChatsSvc.setChatMuted(chat, false);
                    chat.muteType = ChatMuteType.temporaryMute.key;
                    chat.muteArgs = finalDate.toIso8601String();
                    ChatRepo.upsertChat(chat, updateFields: const {ChatUpdateField.muteType, ChatUpdateField.muteArgs});
                    updateParent.call();
                    EventDispatcherSvc.emit("refresh", null);
                  }
                }
                rootNavigator.pop();
                return;
              }
              Navigator.of(context, rootNavigator: true).pop();
            },
          ),
          ListTile(
            mouseCursor: MouseCursor.defer,
            title: Text("Text Detection", style: context.theme.textTheme.bodyLarge),
            subtitle: Text(
              "Completely mute this chat, except when a message contains certain text",
              style: context.theme.textTheme.bodySmall!.copyWith(color: context.theme.colorScheme.onSurfaceVariant),
            ),
            onTap: () async {
              final TextEditingController controller = TextEditingController();
              if (chat.parsedMuteType == ChatMuteType.textDetection) {
                controller.text = chat.muteArgs!;
              }
              final rootNavigator = Navigator.of(context, rootNavigator: true);
              await showDialog(context: context, builder: (context) => TextDetectionDialog(controller));
              ChatsSvc.setChatMuted(chat, false);
              chat.muteType = ChatMuteType.textDetection.key;
              chat.muteArgs = controller.text;
              ChatRepo.upsertChat(chat, updateFields: const {ChatUpdateField.muteType, ChatUpdateField.muteArgs});
              updateParent.call();
              EventDispatcherSvc.emit("refresh", null);
              rootNavigator.pop();
            },
          ),
          ListTile(
            mouseCursor: MouseCursor.defer,
            title: Text("Reset chat-specific settings", style: context.theme.textTheme.bodyLarge),
            subtitle: Text(
              "Delete your custom settings",
              style: context.theme.textTheme.bodySmall!.copyWith(color: context.theme.colorScheme.onSurfaceVariant),
            ),
            onTap: () async {
              ChatsSvc.setChatMuted(chat, false);
              chat.muteType = null;
              chat.muteArgs = null;
              ChatRepo.upsertChat(chat, updateFields: const {ChatUpdateField.muteType, ChatUpdateField.muteArgs});
              updateParent.call();
              EventDispatcherSvc.emit("refresh", null);
              Navigator.of(context, rootNavigator: true).pop();
            },
          ),
        ],
      ),
      backgroundColor: context.theme.colorScheme.surfaceContainerHighest,
    );
  }

  bool shouldMuteDateTime(String? muteArgs) {
    if (muteArgs == null) return false;
    DateTime? time = DateTime.tryParse(muteArgs);
    if (time == null) return false;
    return DateTime.now().toLocal().difference(time).inSeconds.isNegative;
  }
}

class TextDetectionDialog extends StatelessWidget {
  const TextDetectionDialog(this.controller, {super.key});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text("Text detection", style: context.theme.textTheme.titleLarge),
      backgroundColor: context.theme.colorScheme.surfaceContainerHighest,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text(
              "Enter any text separated by commas to whitelist notifications for. These are case insensitive.\n\nE.g. 'John,hey guys,homework'\n",
              style: context.theme.textTheme.bodyLarge,
            ),
          ),
          TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: "Enter text to whitelist...",
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: context.theme.colorScheme.outline)),
              focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: context.theme.colorScheme.primary)),
            ),
            onSubmitted: (value) => Navigator.of(context, rootNavigator: true).pop(),
          ),
        ],
      ),
      actions: [
        TextButton(
          child: Text(
            "OK",
            style: context.theme.textTheme.bodyLarge!.copyWith(color: context.theme.colorScheme.primary),
          ),
          onPressed: () {
            Navigator.of(context, rootNavigator: true).pop();
          },
        ),
      ],
    );
  }
}
