import 'dart:async';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/collections/collection_download_button.dart';
import 'package:bluebubbles/app/state/attachment_state.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';

/// iOS skin: the button beside a single received photo or video that saves it, as in Messages. It is there once the
/// media is on the device, and goes away once it has been saved. Collections have their own
/// ([CollectionDownloadButton.wrap]).
class SaveMediaButton extends StatefulWidget {
  const SaveMediaButton({super.key, required this.messageState, required this.part});

  final MessageState messageState;
  final MessagePart part;

  /// Space between the media and the button.
  static const double gap = 14;

  /// Whether [part] is media that can get the button at all.
  static bool isFor(Message message, MessagePart part) =>
      CollectionDownloadButton.isSupported &&
      message.isFromMe == false &&
      !message.isGroupEvent &&
      !message.isInteractive &&
      !message.hasApplePayloadData &&
      !message.isLegacyUrlPreview &&
      !part.isUnsent &&
      part.attachments.length == 1 &&
      !part.hasInlineAttachments &&
      (part.attachments.first.mimeStart == "image" || part.attachments.first.mimeStart == "video");

  @override
  State<SaveMediaButton> createState() => _SaveMediaButtonState();
}

class _SaveMediaButtonState extends State<SaveMediaButton> {
  bool _saving = false;
  AttachmentState? _state;
  StreamSubscription<PlatformFile?>? _fileSub;

  Attachment get _attachment => widget.part.attachments.first;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(SaveMediaButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.messageState != widget.messageState || oldWidget.part.attachments.first.guid != _attachment.guid) {
      _listen();
    }
  }

  @override
  void dispose() {
    _fileSub?.cancel();
    super.dispose();
  }

  /// The media beside this sets its file while it is being built, when an `Obx` here must not be marked for a rebuild,
  /// so the file is followed by hand.
  void _listen() {
    _fileSub?.cancel();
    final guid = _attachment.guid;
    _state = guid == null ? null : widget.messageState.getOrCreateAttachmentState(guid, attachment: _attachment);
    _fileSub = _state?.resolvedFile.listen((_) {
      if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
        SchedulerBinding.instance.addPostFrameCallback((_) => _refresh());
      } else {
        _refresh();
      }
    });
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _save(PlatformFile file) async {
    if (_saving) return;
    _saving = true;
    try {
      if (await AttachmentsSvc.saveToDisk(file)) await AttachmentsSvc.markSavedToDevice(_attachment);
    } catch (e, s) {
      Logger.error("Failed to save attachment ${_attachment.guid}", error: e, trace: s, tag: "SaveMediaButton");
      showSnackbar("Error", "Failed to save attachment!", type: SnackbarType.error);
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final file = _state?.resolvedFile.value;
    if (file == null) return const SizedBox.shrink();
    return Obx(() {
      if (widget.messageState.shouldHideAttachments.value || AttachmentsSvc.isSavedToDevice(_attachment)) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(left: SaveMediaButton.gap),
        child: CollectionDownloadButton(
          attachments: widget.part.attachments,
          onTap: () => _save(file),
          semanticLabel: _attachment.mimeStart == "video" ? "Save video" : "Save photo",
        ),
      );
    });
  }
}
