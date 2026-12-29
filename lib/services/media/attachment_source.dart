import 'dart:typed_data';

/// Platform-agnostic descriptor for where an attachment's payload can be read
/// or streamed from.
///
/// Replaces direct `dart:io` `File` assumptions in UI widgets and media players
/// so the same widget tree can render local files (native), in-memory byte
/// buffers (unsent/picked attachments or Web), and authenticated HTTP streams
/// (Web or uncached remote attachments).
sealed class AttachmentSource {
  const AttachmentSource({this.mimeType, this.fileName});

  /// MIME type of the payload (for example, `image/jpeg` or `video/mp4`).
  final String? mimeType;

  /// Human-readable file name (typically `Attachment.transferName`).
  final String? fileName;

  /// Whether this source points to a file on the local filesystem.
  bool get isLocal => this is LocalFileAttachmentSource;

  /// Whether this source holds the payload directly in memory.
  bool get isMemory => this is MemoryBytesAttachmentSource;

  /// Whether this source streams or fetches the payload over HTTP(S).
  bool get isRemote => this is RemoteStreamAttachmentSource;
}

/// An attachment backed by an existing file path on the local filesystem.
final class LocalFileAttachmentSource extends AttachmentSource {
  const LocalFileAttachmentSource(this.filePath, {super.mimeType, super.fileName});

  /// Absolute path to the file on disk.
  final String filePath;

  @override
  String toString() => 'LocalFileAttachmentSource(filePath: $filePath, mimeType: $mimeType, fileName: $fileName)';
}

/// An attachment backed by an in-memory byte buffer.
final class MemoryBytesAttachmentSource extends AttachmentSource {
  const MemoryBytesAttachmentSource(this.bytes, {super.mimeType, super.fileName});

  /// Raw payload bytes.
  final Uint8List bytes;

  @override
  String toString() => 'MemoryBytesAttachmentSource(length: ${bytes.length}, mimeType: $mimeType, fileName: $fileName)';
}

/// An attachment backed by an authenticated remote HTTP(S) endpoint.
final class RemoteStreamAttachmentSource extends AttachmentSource {
  const RemoteStreamAttachmentSource(this.url, {this.headers = const {}, super.mimeType, super.fileName});

  /// Full download or streaming URI.
  final Uri url;

  /// Optional HTTP headers required to fetch [url].
  final Map<String, String> headers;

  @override
  String toString() =>
      'RemoteStreamAttachmentSource(url: $url, headers: ${headers.keys.toList()}, mimeType: $mimeType, fileName: $fileName)';
}
