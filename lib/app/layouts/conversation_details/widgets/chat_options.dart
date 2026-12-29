import 'package:bluebubbles/app/layouts/conversation_details/dialogs/chat_sync_dialog.dart';
import 'package:bluebubbles/app/layouts/conversation_details/pages/chat_stats/chat_stats_page.dart';
import 'package:bluebubbles/app/layouts/conversation_details/dialogs/sync_time_range_dialog.dart';
import 'package:bluebubbles/app/layouts/conversation_details/dialogs/timeframe_picker.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/reply/reply_thread_popup.dart';
import 'package:bluebubbles/app/layouts/settings/pages/storage/storage_analyzer_panel.dart';
import 'package:bluebubbles/app/layouts/settings/pages/theming/theme_studio/theme_studio_panel.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/content/next_button.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/app/layouts/settings/widgets/settings_widgets.dart';
import 'package:bluebubbles/app/layouts/settings/pages/theming/avatar/avatar_crop.dart';
import 'package:bluebubbles/app/layouts/conversation_details/pages/wallpaper_picker/wallpaper_picker_page.dart';
import 'package:bluebubbles/app/wrappers/theme_switcher.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:universal_io/io.dart';

typedef _RowBuilder = Widget Function(BuildContext context);

class _OptionRow {
  final bool enabled;
  final _RowBuilder build;

  const _OptionRow({required this.enabled, required this.build});
}

class ChatOptions extends StatefulWidget {
  const ChatOptions({super.key, required this.chat});

  final Chat chat;

  @override
  State<StatefulWidget> createState() => _ChatOptionsState();
}

/// iOS replacement for the old single 679-line flat [SettingsSection] — grouped into the same
/// four labeled sections as the Material/Samsung [ExpressiveChatOptions]: Appearance,
/// Conversation, Content & data, Danger zone. Every handler/condition below is unchanged from
/// the flat version; this is a presentation-only reorganization.
class _ChatOptionsState extends State<ChatOptions> with ThemeHelpers {
  Chat get chat => widget.chat;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildAppearanceGroup(context),
          Obx(() => _buildConversationGroup(context)),
          Obx(() => _buildContentGroup(context)),
          Obx(() => _buildDangerZoneGroup(context)),
        ],
      ),
    );
  }

  Widget _group(BuildContext context, String label, List<_OptionRow> rows) {
    final enabledRows = rows.where((r) => r.enabled).toList(growable: false);
    if (enabledRows.isEmpty) return const SizedBox.shrink();

    final children = <Widget>[];
    for (int i = 0; i < enabledRows.length; i++) {
      children.add(enabledRows[i].build(context));
      if (i < enabledRows.length - 1) children.add(const SettingsDivider());
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsHeader(iosSubtitle: iosSubtitle, materialSubtitle: materialSubtitle, text: label),
        SettingsSection(backgroundColor: tileColor, children: children),
      ],
    );
  }

  Widget _buildAppearanceGroup(BuildContext context) {
    final rows = <_OptionRow>[
      _OptionRow(
        enabled: Capabilities.hasLocalFileSystem,
        build: (context) => SettingsTile(
          title: "Change Chat Avatar",
          subtitle: "Set or reset a custom avatar for this chat",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.person_fill,
            materialIcon: Icons.person_outlined,
            containerColor: Colors.blue,
          ),
          onTap: () async {
            if (chat.customAvatarPath != null) {
              showBBDialog(
                context: context,
                title: "Custom Avatar",
                body: "You already have a custom avatar for this chat. What would you like to do?",
                actions: [
                  BBDialogAction(text: "Cancel", onPressed: () => Navigator.of(context, rootNavigator: true).pop()),
                  BBDialogAction(
                    text: "Reset",
                    onPressed: () async {
                      await ChatsSvc.setChatCustomAvatarPath(chat, null);
                      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
                    },
                  ),
                  BBDialogAction(
                    text: "Set New",
                    isDefault: true,
                    onPressed: () async {
                      Navigator.of(context, rootNavigator: true).pop();
                      final result = await Navigator.of(
                        context,
                      ).push<String?>(ThemeSwitcher.buildPageRoute(builder: (context) => AvatarCrop(chat: chat)));
                      if (result != null) {
                        await ChatsSvc.setChatCustomAvatarPath(chat, result);
                      }
                    },
                  ),
                ],
              );
            } else {
              final result = await Navigator.of(
                context,
              ).push<String?>(ThemeSwitcher.buildPageRoute(builder: (context) => AvatarCrop(chat: chat)));
              if (result == null) return;
              await ChatsSvc.setChatCustomAvatarPath(chat, result);
            }
          },
        ),
      ),
      _OptionRow(
        enabled: true,
        build: (context) => SettingsTile(
          title: "Wallpaper",
          subtitle: "Set an image or animated wallpaper for this chat",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.photo_fill,
            materialIcon: Icons.wallpaper,
            containerColor: Colors.deepPurple,
          ),
          trailing: const NextButton(),
          onTap: () => NavigationSvc.push(context, WallpaperPickerPage(chat: chat)),
        ),
      ),
      _OptionRow(
        enabled: true,
        build: (context) => SettingsTile(
          title: "Set Custom Theme",
          subtitle: "Choose light and dark chat themes in Theme Studio",
          backgroundColor: tileColor,
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.paintbrush_fill,
            materialIcon: Icons.palette,
            containerColor: Colors.purple,
          ),
          trailing: const NextButton(),
          onTap: () {
            final lightThemeName = chat.customThemeLight ?? ThemeSvc.getLightTheme().name;
            final darkThemeName = chat.customThemeDark ?? ThemeSvc.getDarkTheme().name;

            NavigationSvc.push(
              context,
              ThemeStudioPanel(
                config: ThemeStudioPanelConfig(
                  initialLightThemeName: lightThemeName,
                  initialDarkThemeName: darkThemeName,
                  adaptiveImagePath: FilesystemSvc.getExistingChatBackgroundPath(chat.guid),
                  adaptiveThemeScopeKey: chat.guid,
                  onApply: (lightTheme, darkTheme) async {
                    final globalLight = ThemeSvc.getLightTheme().name;
                    final globalDark = ThemeSvc.getDarkTheme().name;
                    await ChatsSvc.setChatCustomThemes(
                      chat,
                      lightTheme: lightTheme.name == globalLight ? null : lightTheme.name,
                      darkTheme: darkTheme.name == globalDark ? null : darkTheme.name,
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    ];

    return _group(context, "Appearance", rows);
  }

  Widget _buildConversationGroup(BuildContext context) {
    final chatState = ChatsSvc.getChatState(chat.guid);

    final rows = <_OptionRow>[
      _OptionRow(
        enabled: Capabilities.isAndroid && (FilesystemSvc.androidInfo?.version.sdkInt ?? 0) >= 30,
        build: (context) => SettingsTile(
          title: "Notification Settings",
          subtitle: "Customize sounds, importance, and more for this chat",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.bell_fill,
            materialIcon: Icons.notifications_on,
            containerColor: Colors.deepOrange,
          ),
          trailing: const NextButton(),
          isThreeLine: true,
          onTap: () async {
            await MethodChannelSvc.actions.openConversationNotificationSettings(
              channelId: chat.guid,
              displayName: chat.getTitle(),
            );
          },
        ),
      ),
      _OptionRow(
        enabled: chat.isGroup,
        build: (context) => SettingsSwitch(
          title: "Lock Chat Name",
          subtitle: "Keep this device's chat name even if others change it",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.lock_fill,
            materialIcon: Icons.lock_outline,
            containerColor: Colors.blueGrey,
          ),
          initialVal: chatState?.lockChatName.value ?? chat.lockChatName,
          onChanged: (value) {
            ChatsSvc.setChatLockName(chatState?.chat ?? chat, value);
          },
        ),
      ),
      _OptionRow(
        enabled: chat.isGroup,
        build: (context) => SettingsSwitch(
          title: "Lock Chat Icon",
          subtitle: "Keep this device's chat icon even if others change it",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.photo_fill_on_rectangle_fill,
            materialIcon: Icons.image_outlined,
            containerColor: Colors.brown,
          ),
          initialVal: chatState?.lockChatIcon.value ?? chat.lockChatIcon,
          onChanged: (value) {
            ChatsSvc.setChatLockIcon(chatState?.chat ?? chat, value);
          },
        ),
      ),
      _OptionRow(
        enabled: true,
        build: (context) => SettingsSwitch(
          title: "Pin Conversation",
          subtitle: "Keep this chat pinned to the top of your conversation list",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.pin_fill,
            materialIcon: Icons.push_pin_outlined,
            containerColor: Colors.blue,
          ),
          initialVal: chatState?.isPinned.value ?? chat.isPinned!,
          onChanged: (value) {
            ChatsSvc.setChatPinned(chatState?.chat ?? chat, !(chatState?.isPinned.value ?? chat.isPinned!));
          },
          backgroundColor: tileColor,
        ),
      ),
      _OptionRow(
        enabled: true,
        build: (context) => SettingsSwitch(
          title: "Mute Conversation",
          subtitle: "Silence notifications for this chat",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.bell_slash_fill,
            materialIcon: Icons.notifications_off_outlined,
            containerColor: Colors.grey,
          ),
          initialVal: chatState?.isMuted ?? chat.isMuted,
          onChanged: (value) {
            ChatsSvc.setChatMuted(chatState?.chat ?? chat, value);
          },
          backgroundColor: tileColor,
        ),
      ),
      _OptionRow(
        enabled: true,
        build: (context) => SettingsSwitch(
          title: "Archive Conversation",
          subtitle: "Hide this chat from your main conversation list",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.archivebox_fill,
            materialIcon: Icons.archive_outlined,
            containerColor: Colors.orange,
          ),
          initialVal: chatState?.isArchived.value ?? chat.isArchived!,
          onChanged: (value) {
            ChatsSvc.setChatArchived(chatState?.chat ?? chat, value);
          },
          backgroundColor: tileColor,
        ),
      ),
      _OptionRow(
        enabled: !chat.isGroup && SettingsSvc.settings.enablePrivateAPI.value,
        build: (context) => SettingsSwitch(
          title: "Send Typing Indicators",
          subtitle: "Overrides the global typing indicator setting",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.keyboard_chevron_compact_down,
            materialIcon: Icons.keyboard_alt_outlined,
            containerColor: Colors.green,
          ),
          initialVal:
              chatState?.autoSendTypingIndicators.value ?? SettingsSvc.settings.privateSendTypingIndicators.value,
          onChanged: (value) {
            ChatsSvc.setChatAutoSendTypingIndicators(chatState?.chat ?? chat, value);
          },
          backgroundColor: tileColor,
        ),
      ),
      _OptionRow(
        enabled: !chat.isGroup && SettingsSvc.settings.enablePrivateAPI.value,
        build: (context) => SettingsSwitch(
          title: "Follow Global Setting",
          subtitle:
              "Typing Indicators ${SettingsSvc.settings.privateSendTypingIndicators.value ? "Enabled" : "Disabled"}",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.arrow_2_circlepath,
            materialIcon: Icons.sync,
            containerColor: Colors.teal,
          ),
          initialVal: chatState?.autoSendTypingIndicators.value == null,
          onChanged: (value) {
            ChatsSvc.setChatAutoSendTypingIndicators(
              chatState?.chat ?? chat,
              value ? null : SettingsSvc.settings.privateSendTypingIndicators.value,
            );
          },
        ),
      ),
      _OptionRow(
        enabled: !chat.isGroup && SettingsSvc.settings.enablePrivateAPI.value,
        build: (context) => SettingsSwitch(
          title: "${SettingsSvc.settings.privateManualMarkAsRead.value ? "Automatically " : ""}Send Read Receipts",
          subtitle: "Overrides the global read receipt setting",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.checkmark_circle_fill,
            materialIcon: Icons.done_all,
            containerColor: Colors.blueAccent,
          ),
          initialVal: chatState?.autoSendReadReceipts.value ?? SettingsSvc.settings.privateMarkChatAsRead.value,
          onChanged: (value) {
            ChatsSvc.setChatAutoSendReadReceipts(chatState?.chat ?? chat, value);
          },
          backgroundColor: tileColor,
        ),
      ),
      _OptionRow(
        enabled: !chat.isGroup && SettingsSvc.settings.enablePrivateAPI.value,
        build: (context) => SettingsSwitch(
          title: "Follow Global Setting",
          subtitle:
              "${SettingsSvc.settings.privateManualMarkAsRead.value ? "Automatic " : ""}Read Receipts ${SettingsSvc.settings.privateMarkChatAsRead.value ? "Enabled" : "Disabled"}",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.arrow_2_circlepath,
            materialIcon: Icons.sync,
            containerColor: Colors.teal,
          ),
          initialVal: chatState?.autoSendReadReceipts.value == null,
          onChanged: (value) {
            ChatsSvc.setChatAutoSendReadReceipts(
              chatState?.chat ?? chat,
              value ? null : SettingsSvc.settings.privateMarkChatAsRead.value,
            );
          },
        ),
      ),
    ];

    return _group(context, "Conversation", rows);
  }

  Widget _buildContentGroup(BuildContext context) {
    final rows = <_OptionRow>[
      _OptionRow(
        enabled: true,
        build: (context) => SettingsTile(
          title: "Chat Stats",
          subtitle: "View texting patterns, response times, and activity",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.chart_bar_alt_fill,
            materialIcon: Icons.insights,
            containerColor: Colors.blue,
          ),
          trailing: const NextButton(),
          isThreeLine: true,
          onTap: () => NavigationSvc.push(context, ChatStatsPage(chat: chat)),
        ),
      ),
      _OptionRow(
        enabled: Capabilities.hasLocalFileSystem,
        build: (context) => SettingsTile(
          title: "Storage",
          subtitle: "View and free up attachment storage for this chat",
          backgroundColor: tileColor,
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.chart_pie_fill,
            materialIcon: Icons.pie_chart_outline,
            containerColor: Colors.orange,
          ),
          trailing: const NextButton(),
          isThreeLine: true,
          onTap: () => NavigationSvc.push(context, StorageAnalyzerPanel(initialChat: chat)),
        ),
      ),
      _OptionRow(
        enabled: true,
        build: (context) => SettingsTile(
          title: "View Bookmarks",
          subtitle: "See your bookmarked messages",
          backgroundColor: tileColor,
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.bookmark_fill,
            materialIcon: Icons.bookmark,
            containerColor: Colors.indigo,
          ),
          trailing: const NextButton(),
          onTap: () async {
            showBookmarksThread(cvc(widget.chat), context);
          },
        ),
      ),
      _OptionRow(
        enabled: NameAndPhotoSharingSvc.hasSeenPhotos(chat),
        build: (context) => SettingsTile(
          title: "Show Shared Photos Again",
          subtitle: "Offer photos you already saved or dismissed in this chat again",
          backgroundColor: tileColor,
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.person_crop_circle_badge_plus,
            materialIcon: Icons.person_add,
            containerColor: Colors.blue,
          ),
          onTap: () async {
            await NameAndPhotoSharingSvc.offerPhotosAgain(chat);
          },
        ),
      ),
      _OptionRow(
        enabled: true,
        build: (context) => SettingsTile(
          title: "Fetch Chat Details",
          subtitle: "Get the latest chat title and participants",
          backgroundColor: tileColor,
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.chat_bubble_fill,
            materialIcon: Icons.sms,
            containerColor: Colors.green,
          ),
          onTap: () async {
            final updatedChat = await ChatsSvc.fetchChat(chat.guid);
            if (updatedChat != null) {
              if (chat.isGroup) {
                await _fetchChatIcon(updatedChat, force: true);
              }

              ChatsSvc.updateChat(updatedChat, override: true);
            }
            showSnackbar("Notice", "Fetched details!");
          },
        ),
      ),
      _OptionRow(
        enabled: true,
        build: (context) => SettingsTile(
          title: "Sync Messages",
          subtitle: "Sync messages from the server for a selected time range",
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.arrow_counterclockwise,
            materialIcon: Icons.replay,
            containerColor: Colors.teal,
          ),
          onTap: () async {
            final range = await showSyncTimeRangeDialog(context);
            if (range == null || !context.mounted) return;
            await showDialog(
              context: context,
              barrierDismissible: false,
              builder: (context) =>
                  ChatSyncDialog(chat: chat, initialMessage: "Syncing messages...", start: range.start, end: range.end),
            );
          },
        ),
      ),
      _OptionRow(
        enabled: Capabilities.hasDownloadFolder,
        build: (context) => SettingsTile(
          title: "Download Chat Transcript",
          subtitle: Capabilities.prefersDesktopInteractions
              ? "Left click for a plaintext transcript\nRight click for a PDF transcript"
              : "Tap for a plaintext transcript\nTap and hold for a PDF transcript",
          isThreeLine: true,
          leading: const SettingsLeadingIcon(
            iosIcon: CupertinoIcons.doc_text_fill,
            materialIcon: Icons.note_outlined,
            containerColor: Colors.brown,
          ),
          onTap: () async {
            final date = await showTimeframePicker("Select Timeframe", context, additionalTimeframes: {"6 Hours": 6});
            if (date == null || !context.mounted) return;
            final rootNavigator = Navigator.of(context, rootNavigator: true);
            showDialog(
              context: context,
              builder: (context) => AlertDialog(
                title: Text("Generating document...", style: context.theme.textTheme.titleLarge),
                content: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[const SizedBox(height: 15.0), buildProgressIndicator(context)],
                ),
                backgroundColor: context.theme.colorScheme.surfaceContainerHighest,
              ),
              barrierDismissible: false,
            );
            final messages =
                (chat.id != null
                        ? await MessageRepo.getMessagesForChat(chat.id!, limit: -1, includeDeleted: true)
                        : <Message>[])
                    .reversed
                    .where((e) => e.dateCreated != null && e.dateCreated!.isAfter(date));
            if (messages.isEmpty) {
              rootNavigator.pop();
              showSnackbar("Error", "No messages found!", type: SnackbarType.error);
              return;
            }
            final List<String> lines = [];
            for (Message m in messages) {
              final readStr = m.dateRead != null ? "Read: ${buildFullDate(m.dateRead!)}, " : "";
              final deliveredStr = m.dateDelivered != null ? "Delivered: ${buildFullDate(m.dateDelivered!)}, " : "";
              final sentStr = "Sent: ${buildFullDate(m.dateCreated!)}";
              final text = m.getNotificationText(withSender: true);
              final line = "($readStr$deliveredStr$sentStr) $text";
              lines.add(line);
            }
            final now = DateTime.now().toLocal();
            final filePath = p.join(
              await FilesystemSvc.downloadsDirectory,
              "${chat.getTitle().replaceAll(RegExp(r'[<>:"/\\|?*]'), "")}-transcript-${now.year}${now.month}${now.day}_${now.hour}${now.minute}${now.second}.txt",
            );
            File file = File(filePath);
            await file.create(recursive: true);
            await file.writeAsString(lines.join('\n'));
            rootNavigator.pop();
            showSnackbar("Success", "Saved transcript to the downloads folder", type: SnackbarType.success);
          },
          onLongPress: () async {
            final date = await showTimeframePicker("Select Timeframe", context, additionalTimeframes: {"6 Hours": 6});
            if (date == null || !context.mounted) return;
            final rootNavigator = Navigator.of(context, rootNavigator: true);
            showDialog(
              context: context,
              builder: (context) => AlertDialog(
                title: Text("Generating PDF...", style: context.theme.textTheme.titleLarge),
                content: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[const SizedBox(height: 15.0), buildProgressIndicator(context)],
                ),
                backgroundColor: context.theme.colorScheme.surfaceContainerHighest,
              ),
              barrierDismissible: false,
            );
            final messages =
                (chat.id != null
                        ? await MessageRepo.getMessagesForChat(chat.id!, limit: -1, includeDeleted: true)
                        : <Message>[])
                    .reversed
                    .where((e) => e.dateCreated != null && e.dateCreated!.isAfter(date));
            if (messages.isEmpty) {
              rootNavigator.pop();
              showSnackbar("Error", "No messages found!", type: SnackbarType.error);
              return;
            }
            final doc = pw.Document();
            final List<String> timestamps = [];
            final List<dynamic> content = [];
            final List<Size?> dimensions = [];
            for (Message m in messages) {
              final readStr = m.dateRead != null ? "Read: ${buildFullDate(m.dateRead!)}, " : "";
              final deliveredStr = m.dateDelivered != null ? "Delivered: ${buildFullDate(m.dateDelivered!)}, " : "";
              final sentStr = "Sent: ${buildFullDate(m.dateCreated!)}";
              if (m.hasAttachments) {
                final attachments = m.attachments.where(
                  (e) => e.guid != null && ["image/png", "image/jpg", "image/jpeg"].contains(e.mimeType),
                );
                final files = attachments
                    .map((e) => AttachmentsSvc.getContent(e, autoDownload: false))
                    .whereType<PlatformFile>();
                if (files.isNotEmpty) {
                  for (PlatformFile f in files) {
                    final a = attachments.firstWhere((e) => e.transferName == f.name);
                    timestamps.add(readStr + deliveredStr + sentStr);
                    content.add(pw.MemoryImage(await File(f.path!).readAsBytes()));
                    final aspectRatio = (a.width ?? 150.0) / (a.height ?? 150.0);
                    dimensions.add(Size(400, aspectRatio * 400));
                  }
                }
                timestamps.add(readStr + deliveredStr + sentStr);
                content.add(m.getNotificationText(withSender: true));
                dimensions.add(null);
              } else {
                timestamps.add(readStr + deliveredStr + sentStr);
                content.add(m.getNotificationText(withSender: true));
                dimensions.add(null);
              }
            }
            final font = await PdfGoogleFonts.openSansRegular();
            doc.addPage(
              pw.MultiPage(
                maxPages: 1000,
                header: (pw.Context context) => pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 10),
                  child: pw.Text(
                    chat.getTitle(),
                    textScaleFactor: 2,
                    style: pw.Theme.of(context).defaultTextStyle.copyWith(fontWeight: pw.FontWeight.bold, font: font),
                  ),
                ),
                build: (pw.Context context) => [
                  pw.Partitions(
                    children: [
                      pw.Partition(
                        child: pw.Table(
                          children: List.generate(
                            timestamps.length,
                            (index) => pw.TableRow(
                              children: [
                                pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 10),
                                  child: pw.Text(
                                    timestamps[index],
                                    style: pw.Theme.of(context).defaultTextStyle.copyWith(font: font),
                                  ),
                                ),
                                pw.Container(
                                  child: pw.Padding(
                                    padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 10),
                                    child: content[index] is pw.MemoryImage
                                        ? pw.Image(
                                            content[index],
                                            width: dimensions[index]!.width,
                                            height: dimensions[index]!.height,
                                          )
                                        : pw.Text(content[index].toString(), style: pw.TextStyle(font: font)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
            final now = DateTime.now().toLocal();
            final filePath = p.join(
              await FilesystemSvc.downloadsDirectory,
              "${chat.getTitle().replaceAll(RegExp(r'[<>:"/\\|?*]'), "")}-transcript-${now.year}${now.month}${now.day}_${now.hour}${now.minute}${now.second}.pdf",
            );
            File file = File(filePath);
            await file.create(recursive: true);
            await file.writeAsBytes(await doc.save());
            rootNavigator.pop();
            showSnackbar("Success", "Saved transcript to the downloads folder", type: SnackbarType.success);
          },
        ),
      ),
    ];

    return _group(context, "Content & data", rows);
  }

  Widget _buildDangerZoneGroup(BuildContext context) {
    final rows = <_OptionRow>[
      _OptionRow(
        enabled: true,
        build: (context) => SettingsTile(
          title: "Clear Transcript",
          subtitle: "Delete all messages for this chat on this device",
          leading: SettingsLeadingIcon(
            iosIcon: CupertinoIcons.trash_fill,
            materialIcon: Icons.delete_outlined,
            containerColor: context.theme.colorScheme.error,
          ),
          onTap: () {
            showBBDialog(
              context: context,
              title: "Are You Sure?",
              body:
                  'Clearing the transcript will permanently delete all messages in this chat. It will also prevent any previous messages from being loaded by the app, until you perform a full reset.',
              actions: [
                BBDialogAction(text: "Cancel", onPressed: () => Navigator.of(context, rootNavigator: true).pop()),
                BBDialogAction(
                  text: "Yes",
                  isDefault: true,
                  onPressed: () async {
                    Navigator.of(context, rootNavigator: true).pop();
                    if (chat.id != null) {
                      await ChatRepo.clearTranscript(chat.id!);
                    }
                    EventDispatcherSvc.emit("refresh-messagebloc", {"chatGuid": chat.guid});
                  },
                ),
              ],
            );
          },
        ),
      ),
      _OptionRow(
        enabled: OutgoingMsgHandler.pendingChatGuids.contains(chat.guid),
        build: (context) => SettingsTile(
          title: "Cancel Outgoing Messages",
          subtitle: "Cancel all messages queued to send in this chat",
          leading: SettingsLeadingIcon(
            iosIcon: CupertinoIcons.xmark_circle_fill,
            materialIcon: Icons.cancel_outlined,
            containerColor: context.theme.colorScheme.error,
          ),
          onTap: () => _showCancelConfirmation(context),
        ),
      ),
      _OptionRow(
        enabled:
            chat.people.length > 2 &&
            SettingsSvc.settings.enablePrivateAPI.value &&
            SettingsSvc.serverDetails.supportsGroupChatManagement,
        build: (context) => SettingsTile(
          title: "Leave Chat",
          subtitle: "You will no longer receive messages from this group",
          leading: SettingsLeadingIcon(
            iosIcon: CupertinoIcons.arrow_right_square_fill,
            materialIcon: Icons.logout,
            containerColor: context.theme.colorScheme.error,
          ),
          onTap: () => _leaveChat(context),
        ),
      ),
    ];

    return _group(context, "Danger zone", rows);
  }

  Future<void> _leaveChat(BuildContext context) async {
    await showAreYouSure(
      context,
      title: "Leave Chat?",
      content: const Text(
        "Are you sure you want to leave this chat? You will no longer receive messages from this group.",
      ),
      yesText: "Leave",
      yesColor: context.theme.colorScheme.error,
      onNo: () => Navigator.of(context, rootNavigator: true).pop(),
      onYes: () async {
        Navigator.of(context, rootNavigator: true).pop();
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => const BBProgressDialog(title: "Leaving chat..."),
        );
        final response = await HttpSvc.chat.leave(chat.guid);
        if (!context.mounted) return;
        Navigator.of(context, rootNavigator: true).pop();
        if (response.statusCode == 200) {
          showSnackbar("Notice", "Left chat successfully!");
        } else {
          showSnackbar("Error", "Failed to leave chat!", type: SnackbarType.error);
        }
      },
    );
  }

  void _showCancelConfirmation(BuildContext context) {
    showBBDialog(
      context: context,
      title: "Cancel Outgoing Messages?",
      body: 'This will cancel all messages currently waiting to be sent in this chat. They will be marked as failed.',
      actions: [
        BBDialogAction(text: "Keep Sending", onPressed: () => Navigator.of(context, rootNavigator: true).pop()),
        BBDialogAction(
          text: "Cancel Messages",
          isDestructive: true,
          color: context.theme.colorScheme.error,
          onPressed: () async {
            Navigator.of(context, rootNavigator: true).pop();
            await OutgoingMsgHandler.cancelPendingForChat(chat.guid);
          },
        ),
      ],
    );
  }
}

Future<void> _fetchChatIcon(Chat c, {bool force = false}) async {
  if (!force && c.lockChatIcon) return;
  try {
    final response = await HttpSvc.chat.getIcon(c.guid);
    if (response.statusCode != 200 || isNullOrEmpty(response.data)) {
      if (c.customAvatarPath != null) {
        await ChatsSvc.setChatCustomAvatarPath(c, null);
      }
    } else {
      Logger.debug("Got chat icon for chat ${c.getTitle()}");
      final file = File(FilesystemSvc.chatAvatarPath(c.guid));
      await file.create(recursive: true);
      await file.writeAsBytes(response.data);
      await ChatsSvc.setChatCustomAvatarPath(c, file.path);
    }
  } catch (err, stack) {
    Logger.error("Failed to get chat icon for chat ${c.getTitle()}", error: err, trace: stack);
  }
}
