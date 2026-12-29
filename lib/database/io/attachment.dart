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

  @Transient()
  Map<String, dynamic>? _metadata;
  @Transient()
  String? _rawMetadata;
  @Transient()
  bool _metadataDecoded = true;

  Map<String, dynamic>? get metadata {
    if (!_metadataDecoded) {
      if (_rawMetadata == null) {
        _metadata = null;
      } else {
        try {
          final decoded = jsonDecode(_rawMetadata!);
          _metadata = decoded is Map ? Map<String, dynamic>.from(decoded) : null;
        } catch (_) {
          _metadata = null;
        }
      }
      _metadataDecoded = true;
    }
    return _metadata;
  }

  set metadata(Map<String, dynamic>? value) {
    _metadata = value;
    _rawMetadata = null;
    _metadataDecoded = true;
  }

  Map<String, dynamic>? exif;

  String? get dbMetadata {
    if (!_metadataDecoded) return _rawMetadata;
    return _metadata == null ? null : jsonEncode(_metadata);
  }

  set dbMetadata(String? json) {
    if (json == null) {
      _rawMetadata = null;
      _metadata = null;
      _metadataDecoded = true;
    } else {
      _rawMetadata = json;
      _metadataDecoded = false;
    }
  }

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
    Map<String, dynamic>? metadata,
    this.stickerPlacement,
    this.originalGuid,
    this.exif,
    this.bytes,
    this.webUrl,
    this.hasLivePhoto = false,
    this.isDownloaded = false,
  }) : _metadata = metadata;
}
