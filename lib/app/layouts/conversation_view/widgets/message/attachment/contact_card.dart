import 'dart:convert';

import 'package:bluebubbles/app/components/avatars/contact_avatar_widget.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart';

class ContactCard extends StatefulWidget {
  const ContactCard({super.key, required this.file, required this.attachment});
  final PlatformFile file;
  final Attachment attachment;

  @override
  State<ContactCard> createState() => _ContactCardState();
}

class _ContactCardState extends State<ContactCard> with AutomaticKeepAliveClientMixin, ThemeHelpers {
  ContactV2? contact;

  @override
  void initState() {
    super.initState();
    init();
  }

  void init() async {
    final rawBytes = await MediaStoreSvc.readFileBytes(bytes: widget.file.bytes, localPath: widget.file.path);
    if (rawBytes == null) return;
    final appleContact = utf8.decode(rawBytes, allowMalformed: true);

    final lines = appleContact.split("\n");
    final indices = <int>[];
    final avatarLines = <String>[];
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].startsWith(" ")) {
        indices.add(i);
      }
    }

    if (indices.isNotEmpty && indices.first > 0) {
      avatarLines.add(lines[indices.first - 1].trim());
    }

    for (int i in indices) {
      avatarLines.add(lines[i].trim());
    }

    if (indices.isNotEmpty) {
      final start = indices.first > 0 ? indices.first - 1 : 0;
      lines.removeRange(start, indices.last + 1);
    }

    final avatarStr = avatarLines.join();

    try {
      contact = AttachmentsSvc.parseAppleContact(appleContact);
    } catch (ex) {
      contact = ContactV2(displayName: "Invalid Contact", nativeContactId: randomString(8));
    }

    if (contact != null && avatarStr.isNotEmpty) {
      try {
        final b64 = "/${avatarStr.split("/").sublist(1).join('/').trim()}";
        final bytes = base64Decode(b64);
        final stableId = widget.attachment.guid ?? contact!.nativeContactId;
        final cacheKey = 'contact_card_${sanitizeFileName(stableId)}.jpg';
        await MediaStoreSvc.writeCachedAsset(MediaCacheNamespace.contactCards, cacheKey, bytes);
        contact!.avatarPath = CachedAssetImageProvider.formatUri(MediaCacheNamespace.contactCards, cacheKey);
      } catch (_) {}
    }

    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return SizedBox(
      height: 60,
      width: 250,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () async {
            if (!Capabilities.hasLocalFileSystem || widget.file.path == null) {
              final source = MediaStoreSvc.resolveAttachmentSource(widget.attachment);
              await MediaStoreSvc.saveOrDownloadFile(
                fileName: widget.file.name,
                bytes: widget.file.bytes ?? (source is MemoryBytesAttachmentSource ? source.bytes : null),
                remoteUrl: source is RemoteStreamAttachmentSource ? source.url : null,
                mimeType: widget.attachment.mimeType,
              );
            } else {
              await OpenFilex.open(
                join(FilesystemSvc.attachmentsPath, widget.attachment.guid!, basename(widget.file.path!)),
                type: widget.attachment.mimeType,
              );
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Expanded(
                  child: Text(
                    contact?.computedDisplayName ?? 'Unknown',
                    style: context.theme.textTheme.bodyLarge!.copyWith(fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                    softWrap: true,
                  ),
                ),
                const SizedBox(width: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    ContactAvatarWidget(handle: Handle(), contact: contact, borderThickness: 0.5),
                    Padding(
                      padding: const EdgeInsets.only(left: 5.0),
                      child: Icon(
                        iOS ? CupertinoIcons.forward : Icons.arrow_forward,
                        color: context.theme.colorScheme.outline,
                        size: 15,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}
