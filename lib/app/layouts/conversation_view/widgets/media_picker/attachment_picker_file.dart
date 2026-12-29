import 'dart:typed_data';

import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/parts/media_corner_badge.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:mime_type/mime_type.dart';
import 'package:photo_manager/photo_manager.dart';

/// One photo or video in the attachment picker, shown with a small thumbnail made from the original
class AttachmentPickerFile extends StatefulWidget {
  const AttachmentPickerFile({
    super.key,
    required this.onTap,
    required this.data,
    required this.controller,
  });

  final AssetEntity data;
  final Function() onTap;
  final ConversationViewController controller;

  @override
  State<AttachmentPickerFile> createState() => _AttachmentPickerFileState();
}

class _AttachmentPickerFileState extends State<AttachmentPickerFile> with ThemeHelpers {
  String? filePath;
  Uint8List? thumbnail;
  bool isLoading = true;
  bool hasError = false;

  @override
  void initState() {
    super.initState();
    loadFilePath();
  }

  Future<void> loadFilePath() async {
    try {
      final file = await widget.data.file;
      if (file == null) {
        setState(() {
          hasError = true;
          isLoading = false;
        });
        return;
      }

      filePath = file.path;
      thumbnail = await widget.data.thumbnailDataWithSize(const ThumbnailSize.square(400));

      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          hasError = true;
          isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final hideAttachments = SettingsSvc.settings.redactedMode.value && SettingsSvc.settings.hideAttachments.value;
      bool containsThis = widget.controller.pickedAttachments.firstWhereOrNull((e) => e.path == filePath) != null;

      return AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: EdgeInsets.all(containsThis ? 10 : 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: widget.onTap,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              // Show image/thumbnail
              if (!isLoading && !hasError && !hideAttachments) _buildImage(),

              if (!isLoading && !hasError && !hideAttachments && mime(filePath) == "image/gif")
                const MediaCornerBadge(icon: Icons.gif_box_outlined, label: 'GIF'),

              // Show placeholder while loading or on error
              if (isLoading || hasError || hideAttachments) _buildPlaceholder(context),

              // Show selection indicator or video icon
              if (containsThis || widget.data.type == AssetType.video) _buildOverlayIcon(context, containsThis),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildImage() {
    if (thumbnail != null) {
      return Positioned.fill(
        child: Image.memory(
          thumbnail!,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.low, // Low quality is fine for thumbnails
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (frame == null) {
              return ColoredBox(color: context.theme.colorScheme.surfaceContainerHighest);
            }
            return child;
          },
          errorBuilder: (context, error, stackTrace) {
            return _buildPlaceholderContent(context);
          },
        ),
      );
    }

    return _buildPlaceholder(context);
  }

  Widget _buildPlaceholder(BuildContext context) {
    return Positioned.fill(
      child: _buildPlaceholderContent(context),
    );
  }

  Widget _buildPlaceholderContent(BuildContext context) {
    return Container(
      color: context.theme.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: isLoading
          ? const CupertinoActivityIndicator()
          : Text(
              mime(filePath) ?? "",
              textAlign: TextAlign.center,
            ),
    );
  }

  Widget _buildOverlayIcon(BuildContext context, bool containsThis) {
    return Container(
      decoration: containsThis
          ? BoxDecoration(
              shape: BoxShape.circle,
              color: context.theme.colorScheme.primary,
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(5.0),
        child: Icon(
          containsThis
              ? (SettingsSvc.settings.skin.value == Skins.iOS ? CupertinoIcons.check_mark : Icons.check)
              : (SettingsSvc.settings.skin.value == Skins.iOS
                  ? CupertinoIcons.play_circle_fill
                  : Icons.play_circle_filled),
          color: context.theme.colorScheme.onPrimary,
          size: containsThis ? 18 : 50,
        ),
      ),
    );
  }

}
