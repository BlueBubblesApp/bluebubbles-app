import 'package:bluebubbles/app/state/attachment_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AttachmentState', () {
    test('initializes transferState from isDownloaded and isSending from temp GUID', () {
      final incoming = AttachmentState(Attachment(guid: 'att-1', transferName: 'a.jpg', isDownloaded: false));
      expect(incoming.transferState.value, AttachmentTransferState.idle);
      expect(incoming.isSending.value, isFalse);
      expect(incoming.hasError.value, isFalse);

      final downloaded = AttachmentState(Attachment(guid: 'att-2', transferName: 'b.jpg', isDownloaded: true));
      expect(downloaded.transferState.value, AttachmentTransferState.complete);

      final outgoingTemp = AttachmentState(Attachment(guid: 'temp-att-1', transferName: 'c.jpg', isDownloaded: true));
      expect(outgoingTemp.isSending.value, isTrue);
    });

    test('transitions through uploading -> complete, queued -> downloading -> processing -> error cleanly', () {
      final state = AttachmentState(Attachment(guid: 'temp-1', transferName: 'video.mp4'));

      state.updateTransferStateInternal(AttachmentTransferState.uploading, progress: 0.25);
      expect(state.isSending.value, isTrue);
      expect(state.uploadProgress.value, 0.25);
      expect(state.downloadProgress.value, isNull);

      // Progress clamping
      state.updateUploadProgressInternal(1.5);
      expect(state.uploadProgress.value, 1.0);
      state.updateUploadProgressInternal(-0.2);
      expect(state.uploadProgress.value, 0.0);

      // Temp -> real GUID swap clears isSending even while transferState is still uploading
      state.updateGuidInternal('real-att-1');
      expect(state.guid.value, 'real-att-1');
      expect(state.attachment.guid, 'real-att-1');
      expect(state.isSending.value, isFalse);

      state.updateTransferStateInternal(AttachmentTransferState.complete);
      expect(state.uploadProgress.value, isNull);
      expect(state.hasError.value, isFalse);

      // Download lifecycle
      state.updateTransferStateInternal(AttachmentTransferState.queued);
      expect(state.downloadProgress.value, 0.0);

      state.updateTransferStateInternal(AttachmentTransferState.downloading, progress: 0.6);
      expect(state.downloadProgress.value, 0.6);

      state.updateTransferStateInternal(AttachmentTransferState.processing);
      expect(state.downloadProgress.value, 1.0);

      state.updateTransferStateInternal(AttachmentTransferState.error);
      expect(state.hasError.value, isTrue);
      expect(state.isSending.value, isFalse);
    });

    test('updateFromAttachment updates metadata without clobbering error state, and resetForRetryInternal restarts upload', () {
      final state = AttachmentState(
        Attachment(guid: 'temp-fail', transferName: 'pic.jpg', mimeType: 'image/jpeg', isDownloaded: false),
      );
      state.updateTransferStateInternal(AttachmentTransferState.error);
      state.updateResolvedFileInternal(PlatformFile(name: 'pic.jpg', size: 10));

      // Incoming metadata update with isDownloaded=true must NOT overwrite an error state
      state.updateFromAttachment(
        Attachment(
          guid: 'temp-fail',
          transferName: 'pic_renamed.jpg',
          mimeType: 'image/png',
          width: 800,
          height: 600,
          totalBytes: 4096,
          isDownloaded: true,
        ),
      );
      expect(state.transferName.value, 'pic_renamed.jpg');
      expect(state.mimeType.value, 'image/png');
      expect(state.width.value, 800);
      expect(state.height.value, 600);
      expect(state.totalBytes.value, 4096);
      expect(state.isDownloaded.value, isTrue);
      expect(state.transferState.value, AttachmentTransferState.error);

      // Retry clears resolvedFile, assigns new temp GUID, and jumps straight to uploading
      state.resetForRetryInternal('temp-retry-2');
      expect(state.guid.value, 'temp-retry-2');
      expect(state.resolvedFile.value, isNull);
      expect(state.transferState.value, AttachmentTransferState.uploading);
      expect(state.isSending.value, isTrue);
      expect(state.hasError.value, isFalse);
      state.dispose();
    });
  });
}
