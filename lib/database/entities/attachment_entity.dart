import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:bluebubbles/models/sticker_placement.dart';
import 'package:mime_type/mime_type.dart';

import 'message_entity.dart';

class Attachment {
  int? id;
  int? originalROWID;
  String? guid;

  /// Foreign key to the owning message row, paired with optional hydrated [message].
  int? messageId;
  Message? message;

  String? uti;
  String? mimeType;
  bool? isOutgoing;
  String? transferName;
  int? totalBytes;
  int? height;
  int? width;

  /// Transient in-memory payload bytes (never persisted in SQLite).
  Uint8List? bytes;

  String? webUrl;
  bool hasLivePhoto;
  bool isDownloaded;

  Map<String, dynamic>? metadata;
  Map<String, dynamic>? exif;

  /// The guid this attachment was first delivered under. Messages re-keys a row after delivery, so a client can hold
  /// this one while the server now serves another; see `AttachmentActions.adoptRekeyedGuids`. Transient.
  String? originalGuid;

  /// Where the sender put a sticker placed on a message part, as the server's `stickerPlacement`
  /// (`xScalar`, `yScalar`, `scale`, `rotation`, `parentPreviewWidth`). Read it through [StickerPlacement.tryParse].
  Map<String, dynamic>? stickerPlacement;

  Attachment({
    this.id,
    this.originalROWID,
    this.guid,
    this.messageId,
    this.message,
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
  }) {
    messageId ??= message?.id;
  }

  /// Convert JSON to [Attachment].
  factory Attachment.fromMap(Map<String, dynamic> json) {
    String? mimeType = json["mimeType"] as String?;
    if (json["uti"] == "com.apple.coreaudio_format" || json['transferName'].toString().endsWith(".caf")) {
      mimeType = "audio/caf";
    }

    Map<String, dynamic>? metadata;
    final rawMetadata = json["metadata"];
    if (rawMetadata is String && rawMetadata.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMetadata);
        if (decoded is Map) metadata = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    } else if (rawMetadata is Map) {
      metadata = Map<String, dynamic>.from(rawMetadata);
    }

    // exif uses null = never loaded, {} = loaded with no EXIF data.
    Map<String, dynamic>? exif;
    final rawExif = json["exif"];
    if (rawExif is String && rawExif.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawExif);
        if (decoded is Map) exif = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    } else if (rawExif is Map) {
      exif = Map<String, dynamic>.from(rawExif);
    }

    return Attachment(
      id: json["ROWID"] ?? json["id"],
      originalROWID: json["originalROWID"],
      guid: json["guid"] as String?,
      messageId: json["messageId"] as int?,
      uti: json["uti"] as String?,
      mimeType: mimeType ?? mime(json['transferName'] as String?),
      isOutgoing: json["isOutgoing"] == true,
      transferName: json['transferName'] as String?,
      totalBytes: json['totalBytes'] is int ? json['totalBytes'] as int : 0,
      height: json["height"] ?? 0,
      width: json["width"] ?? 0,
      webUrl: json["webUrl"] as String?,
      metadata: metadata,
      // Kept only when complete, so a stored placement can always be laid out.
      stickerPlacement: StickerPlacement.tryParse(json["stickerPlacement"])?.toMap(),
      originalGuid: json["originalGuid"] as String?,
      exif: exif,
      hasLivePhoto: json["hasLivePhoto"] ?? false,
      isDownloaded: json["isDownloaded"] ?? false,
    );
  }

  String getFriendlySize({int decimals = 2, bool withSuffix = true}) {
    double size = (totalBytes ?? 0).toDouble() / 1024000.0;
    String postfix = "MB";
    if (size < 1) {
      size = size * 1024;
      postfix = "KB";
    } else if (size > 1024) {
      size = size / 1024;
      postfix = "GB";
    }
    return "${size.toStringAsFixed(decimals)}${withSuffix ? " $postfix" : ""}";
  }

  /// Numeric EXIF orientation (1-8, per the EXIF spec). Defaults to 1
  /// (normal, no rotation) when unknown.
  int get orientation => (metadata?['_orientation'] as num?)?.toInt() ?? 1;

  /// True when [orientation] implies a 90/270 rotation, meaning raw pixel
  /// width/height must be swapped to get the visual (display) size.
  bool get orientationSwapsDimensions => orientation == 5 || orientation == 6 || orientation == 7 || orientation == 8;

  /// Raw (unrotated, decode-native) pixel width -- prefers the new metadata keys,
  /// falls back to the legacy `width` DB field for attachments processed before
  /// orientation tracking was added.
  int? get rawWidth {
    final raw = (metadata?['_raw_width'] as num?)?.toInt();
    if (raw != null && raw > 0) return raw;
    if (width != null && width! > 0) return width;
    return null;
  }

  /// Raw (unrotated, decode-native) pixel height. See [rawWidth].
  int? get rawHeight {
    final raw = (metadata?['_raw_height'] as num?)?.toInt();
    if (raw != null && raw > 0) return raw;
    if (height != null && height! > 0) return height;
    return null;
  }

  /// Returns the best available width for display purposes (i.e. the visual,
  /// post-rotation size). Falls back to a `width` key in metadata (e.g. sent
  /// by the server before local dimension extraction runs) when raw
  /// dimensions aren't known yet.
  int? get displayWidth {
    final w = rawWidth, h = rawHeight;
    if (w == null || h == null) return (metadata?['width'] as num?)?.toInt();
    return orientationSwapsDimensions ? h : w;
  }

  /// Returns the best available height for display purposes. See [displayWidth].
  int? get displayHeight {
    final w = rawWidth, h = rawHeight;
    if (w == null || h == null) return (metadata?['height'] as num?)?.toInt();
    return orientationSwapsDimensions ? w : h;
  }

  bool get hasValidSize => (displayWidth ?? 0) > 0 && (displayHeight ?? 0) > 0;

  /// The logical-point box this attachment occupies inline, given the bubble's
  /// [maxWidth].
  ///
  /// This is the **single source of truth** for that box. The download
  /// placeholder, the decode placeholder, and the decoded image all reserve
  /// exactly this, so nothing moves as an attachment progresses from
  /// "downloading" to "rendered".
  ({double width, double height}) displayBox(double maxWidth, [double maxHeight = double.infinity]) {
    final fallbackHeight = maxWidth / aspectRatio;
    double boxWidth = math.min(displayWidth?.toDouble() ?? maxWidth, maxWidth);
    double boxHeight = math.min(displayHeight?.toDouble() ?? fallbackHeight, fallbackHeight);
    if (boxHeight > maxHeight) {
      boxWidth *= maxHeight / boxHeight;
      boxHeight = maxHeight;
    }
    return (width: boxWidth, height: boxHeight);
  }

  double get aspectRatio => hasValidSize ? (displayWidth! / displayHeight!).abs() : 0.78;

  String? get mimeStart => mimeType?.split("/").first;

  /// Short human-readable label for [mimeType] (e.g., "PDF", "JPEG", "Image", "Video", "File").
  String get friendlyName {
    final mt = mimeType;
    if (mt == null || mt.isEmpty) return 'File';
    final exact = _mimeTypeFriendlyNames[mt.toLowerCase()];
    if (exact != null) return exact;
    if (mt.startsWith('image/')) return 'Image';
    if (mt.startsWith('video/')) return 'Video';
    if (mt.startsWith('audio/')) return 'Audio';
    if (mt.startsWith('text/')) return 'Text';
    return 'File';
  }

  bool get isImage => mimeStart == 'image';

  bool get isVideo => mimeStart == 'video';

  bool get isAudio => mimeStart == 'audio';

  bool get isGif => mimeType?.contains('gif') ?? false;

  bool get canCompress => mimeStart == "image" && !(mimeType?.contains("gif") ?? false);

  /// Extension used for the on-disk conversion of formats Flutter can't decode natively.
  ///
  /// HEIC becomes JPEG unless transparent ([isSeeThrough]); TIFF and transparent HEICs stay PNG.
  String get convertedExtension => (mimeType?.contains('image/hei') ?? false) && !isSeeThrough ? "jpg" : "png";

  /// Stickers and Genmoji are HEICs with transparency, which a JPEG would fill in. Small, so PNG costs little.
  bool get isSeeThrough {
    if (mimeType == "image/heic-sequence") return true;
    final parent = message;
    if (parent == null) return false;
    return parent.isSticker ||
        parent.isStickerTapback ||
        parent.attributedBody.any((b) => b.runs.any((r) => r.isEmojiImage && r.attributes!.attachmentGuid == guid));
  }

  /// Parsed [StickerPlacement] if [stickerPlacement] is present and valid.
  StickerPlacement? get parsedStickerPlacement => StickerPlacement.tryParse(stickerPlacement);

  /// Takes [incoming]'s live photo and outgoing flags without ever clearing them: a push copy leaves both out, which
  /// reads as false, and neither turns back off once set.
  void takeFlagsFrom(Attachment incoming) {
    hasLivePhoto = hasLivePhoto || incoming.hasLivePhoto;
    isOutgoing = isOutgoing == true || incoming.isOutgoing == true;
  }

  static Attachment merge(Attachment attachment1, Attachment attachment2) {
    attachment1.id ??= attachment2.id;
    attachment1.originalROWID ??= attachment2.originalROWID;
    attachment1.bytes ??= attachment2.bytes;
    attachment1.guid ??= attachment2.guid;
    attachment1.height ??= attachment2.height;
    attachment1.width ??= attachment2.width;
    attachment1.isOutgoing ??= attachment2.isOutgoing;
    attachment1.mimeType ??= attachment2.mimeType;
    attachment1.totalBytes ??= attachment2.totalBytes;
    attachment1.transferName ??= attachment2.transferName;
    attachment1.uti ??= attachment2.uti;
    attachment1.webUrl ??= attachment2.webUrl;
    attachment1.metadata = _mergeTopLevelDicts(attachment1.metadata, attachment2.metadata);
    attachment1.exif = _mergeTopLevelDicts(attachment1.exif, attachment2.exif);
    attachment1.stickerPlacement ??= attachment2.stickerPlacement;
    attachment1.originalGuid ??= attachment2.originalGuid;
    if (attachment2.hasLivePhoto) {
      attachment1.hasLivePhoto = attachment2.hasLivePhoto;
    }
    // Only overwrite isDownloaded if the new attachment is downloaded.
    if (!attachment1.isDownloaded && attachment2.isDownloaded) {
      attachment1.isDownloaded = attachment2.isDownloaded;
    }
    if (attachment1.message == null && attachment2.message != null) {
      attachment1.message = attachment2.message;
    }
    attachment1.messageId ??= attachment2.messageId ?? attachment1.message?.id;
    return attachment1;
  }

  Attachment copyWith({
    int? id,
    int? originalROWID,
    String? guid,
    int? messageId,
    Message? message,
    String? uti,
    String? mimeType,
    bool? isOutgoing,
    String? transferName,
    int? totalBytes,
    int? height,
    int? width,
    Uint8List? bytes,
    String? webUrl,
    bool? hasLivePhoto,
    bool? isDownloaded,
    Map<String, dynamic>? metadata,
    Map<String, dynamic>? exif,
    String? originalGuid,
    Map<String, dynamic>? stickerPlacement,
  }) {
    return Attachment(
      id: id ?? this.id,
      originalROWID: originalROWID ?? this.originalROWID,
      guid: guid ?? this.guid,
      messageId: messageId ?? this.messageId,
      message: message ?? this.message,
      uti: uti ?? this.uti,
      mimeType: mimeType ?? this.mimeType,
      isOutgoing: isOutgoing ?? this.isOutgoing,
      transferName: transferName ?? this.transferName,
      totalBytes: totalBytes ?? this.totalBytes,
      height: height ?? this.height,
      width: width ?? this.width,
      bytes: bytes ?? this.bytes,
      webUrl: webUrl ?? this.webUrl,
      hasLivePhoto: hasLivePhoto ?? this.hasLivePhoto,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      metadata: metadata ?? (this.metadata == null ? null : Map<String, dynamic>.from(this.metadata!)),
      exif: exif ?? (this.exif == null ? null : Map<String, dynamic>.from(this.exif!)),
      originalGuid: originalGuid ?? this.originalGuid,
      stickerPlacement: stickerPlacement ??
          (this.stickerPlacement == null ? null : Map<String, dynamic>.from(this.stickerPlacement!)),
    );
  }

  Map<String, dynamic> toMap() {
    final resolvedMessageId = messageId ?? message?.id;
    return {
      "ROWID": id,
      "originalROWID": originalROWID,
      "guid": guid,
      "messageId": ?resolvedMessageId,
      "uti": uti,
      "mimeType": mimeType,
      "isOutgoing": isOutgoing ?? false,
      "transferName": transferName,
      "totalBytes": totalBytes,
      "height": height,
      "width": width,
      if (webUrl != null) "webUrl": webUrl,
      "metadata": metadata == null ? null : jsonEncode(metadata),
      if (stickerPlacement != null) "stickerPlacement": stickerPlacement,
      if (originalGuid != null) "originalGuid": originalGuid,
      "exif": exif == null ? null : jsonEncode(exif),
      "hasLivePhoto": hasLivePhoto,
      "isDownloaded": isDownloaded,
    };
  }
}

const _mimeTypeFriendlyNames = <String, String>{
  'application/pdf': 'PDF',
  'application/zip': 'ZIP',
  'application/x-zip-compressed': 'ZIP',
  'application/x-tar': 'TAR',
  'application/gzip': 'GZIP',
  'application/x-gzip': 'GZIP',
  'application/json': 'JSON',
  'application/xml': 'XML',
  'application/msword': 'Word',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'Word',
  'application/vnd.ms-excel': 'Excel',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'Excel',
  'application/vnd.ms-powerpoint': 'PowerPoint',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation': 'PowerPoint',
  'application/rtf': 'RTF',
  'audio/mpeg': 'MP3',
  'audio/mp4': 'Audio',
  'audio/aac': 'AAC',
  'audio/wav': 'WAV',
  'audio/x-wav': 'WAV',
  'audio/caf': 'Audio',
  'audio/ogg': 'OGG',
  'audio/flac': 'FLAC',
  'audio/x-flac': 'FLAC',
  'audio/amr': 'AMR',
  'image/jpeg': 'JPEG',
  'image/png': 'PNG',
  'image/gif': 'GIF',
  'image/webp': 'WebP',
  'image/bmp': 'BMP',
  'image/tiff': 'TIFF',
  'image/svg+xml': 'SVG',
  'image/heic': 'HEIC',
  'image/heif': 'HEIF',
  'video/mp4': 'MP4',
  'video/quicktime': 'MOV',
  'video/x-msvideo': 'AVI',
  'video/webm': 'WebM',
  'video/x-matroska': 'MKV',
  'video/3gpp': '3GP',
  'video/mpeg': 'MPEG',
  'text/plain': 'Text',
  'text/html': 'HTML',
  'text/css': 'CSS',
  'text/javascript': 'JS',
  'text/csv': 'CSV',
  'text/xml': 'XML',
};

Map<String, dynamic> _mergeTopLevelDicts(Map<String, dynamic>? d1, Map<String, dynamic>? d2) {
  if (d1 == null && d2 == null) return {};
  if (d1 == null && d2 != null) return Map<String, dynamic>.from(d2);
  if (d1 != null && d2 == null) return d1;

  for (final entry in d2!.entries) {
    if (d1!.containsKey(entry.key)) continue;
    d1[entry.key] = entry.value;
  }
  return d1!;
}
