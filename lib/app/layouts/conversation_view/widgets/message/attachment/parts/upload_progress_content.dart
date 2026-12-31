import 'package:bluebubbles/app/components/circle_progress_bar.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/other_file.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/video_player.dart';
import 'package:bluebubbles/app/state/attachment_state_scope.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Stands in for an outgoing attachment that isn't drawn by its own viewer until it's sent: a preview (if available)
/// under the [UploadOverlay].
class UploadProgressContent extends StatelessWidget {
  const UploadProgressContent({
    super.key,
    required this.isiOS,
    required this.cvController,
  });

  final bool isiOS;
  final ConversationViewController? cvController;

  Widget _buildPreview(BuildContext context) {
    final attachmentState = AttachmentStateScope.of(context);
    final attachment = attachmentState.attachment;
    final previewFile = attachmentState.uploadPreviewFile.value;
    final isFromMe = MessageStateScope.of(context).isFromMe.value;
    if (previewFile != null && attachment.mimeStart == "video" && !SettingsSvc.settings.highPerfMode.value) {
      return VideoPlayer(
        attachment: attachment,
        file: previewFile,
        controller: cvController,
        isFromMe: isFromMe,
      );
    }
    return Container(
      color: context.theme.colorScheme.surfaceContainerHighest,
      child: OtherFileRow(attachment: attachment, file: previewFile),
    );
  }

  @override
  Widget build(BuildContext context) {
    return UploadOverlay(
      uploading: true,
      dims: AttachmentStateScope.of(context).uploadPreviewFile.value != null,
      isiOS: isiOS,
      child: _buildPreview(context),
    );
  }
}

/// Draws [child] as an outgoing attachment that is [uploading]: dimmed, untappable, with a cancel button and, except
/// on the iOS skin, an upload progress ring.
///
/// [child] keeps its place in the tree when [uploading] changes, so an attachment drawn by the same widget before
/// and after it's sent keeps its state, and the dimming fades out rather than switching off.
class UploadOverlay extends StatelessWidget {
  const UploadOverlay({
    super.key,
    required this.uploading,
    required this.isiOS,
    required this.child,
    this.dims = true,
  });

  final bool uploading;
  final bool isiOS;
  final Widget child;

  /// Whether [child] is dimmed while uploading. A stand-in with no preview isn't.
  final bool dims;

  static const Duration _fade = Duration(milliseconds: 200);

  @override
  Widget build(BuildContext context) {
    final attachmentState = AttachmentStateScope.of(context);
    final messageState = MessageStateScope.of(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        IgnorePointer(
          ignoring: uploading,
          child: AnimatedOpacity(
            opacity: uploading && dims ? 0.64 : 1.0,
            duration: _fade,
            curve: Curves.easeOut,
            child: child,
          ),
        ),
        // Top-left: circular cancel / waiting chip — styled like the Live photo tag.
        if (uploading)
          Positioned(
            top: 8,
            left: 8,
            child: Obx(() {
              if (messageState.error.value != 0) return const SizedBox.shrink();
              final isSending = (attachmentState.uploadProgress.value ?? 0.0) < 1.0;
              return GestureDetector(
                onTap: isSending ? () => OutgoingMsgHandler.latestCancelToken?.cancel("User cancelled send.") : null,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Icon(
                      isSending ? Icons.close : Icons.access_time,
                      size: 13,
                      color: Colors.white,
                    ),
                  ),
                ),
              );
            }),
          ),
        // Top-right: pill backdrop (matches cancel button) with a smaller
        // progress ring inset inside it. The iOS skin shows a bar under the
        // message instead (MessageUploadProgress).
        if (uploading && !isiOS)
          Positioned(
            top: 8,
            right: 16,
            child: Obx(() {
              return Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircleProgressBar(
                      value: attachmentState.uploadProgress.value ?? 0.0,
                      backgroundColor: Colors.white.withValues(alpha: 0.35),
                      foregroundColor: Theme.of(context).colorScheme.primary,
                      strokeWidth: 2.0,
                    ),
                  ),
                ),
              );
            }),
          ),
      ],
    );
  }
}
