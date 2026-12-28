import 'dart:convert';
import 'dart:typed_data';

import 'package:objectbox/objectbox.dart';

import 'message.dart';

/// Legacy ObjectBox entity struct used solely by `lib/generated/objectbox.g.dart`
/// for native ObjectBox → Drift migration and baseline benchmarks.
@Entity()
class Attachment {
  int? id;
  int? originalROWID;

  @Index(type: IndexType.value)
  @Unique()
  String? guid;

  String? uti;
  String? mimeType;
  bool? isOutgoing;
  String? transferName;
  int? totalBytes;
  int? height;
  int? width;

  @Transient()
  Uint8List? bytes;

  String? webUrl;
  bool hasLivePhoto;
  bool isDownloaded;

  final message = ToOne<Message>();

  Map<String, dynamic>? metadata;
  Map<String, dynamic>? exif;

  String? get dbMetadata => metadata == null ? null : jsonEncode(metadata);
  set dbMetadata(String? json) => metadata = json == null ? null : jsonDecode(json) as Map<String, dynamic>;

  @Transient()
  String? originalGuid;

  @Property(uid: 5276996574275850643)
  Map<String, dynamic>? stickerPlacement;

  Attachment({
    this.id,
    this.originalROWID,
    this.guid,
    this.uti,
    this.mimeType,
    this.isOutgoing,
    this.transferName,
    this.totalBytes,
    this.height,
    this.width,
    this.metadata,
    this.stickerPlacement,
    this.originalGuid,
    this.exif,
    this.bytes,
    this.webUrl,
    this.hasLivePhoto = false,
    this.isDownloaded = false,
  });
}
