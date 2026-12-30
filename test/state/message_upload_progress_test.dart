import 'package:bluebubbles/app/state/attachment_state.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

const _guid = 'temp-1';

/// A message being sent with one attachment per entry of [sizes], in bytes, none uploading yet.
MessageState _sending(List<int?> sizes) {
  final state = MessageState(Message(guid: _guid, isFromMe: true, dateCreated: DateTime.now()));
  for (int i = 0; i < sizes.length; i++) {
    state.getOrCreateAttachmentState(
      '$_guid-$i',
      attachment: Attachment(guid: '$_guid-$i', totalBytes: sizes[i]),
    );
  }
  return state;
}

void _upload(MessageState state, int index, double progress) => state
    .getAttachmentState('$_guid-$index')!
    .updateTransferStateInternal(AttachmentTransferState.uploading, progress: progress);

void main() {
  setUpAll(() {
    GetIt.I.registerSingleton<SettingsService>(SettingsService()..settings = Settings());
  });

  test('is null when nothing is uploading', () {
    expect(_sending([]).uploadProgress, isNull);
    expect(_sending([100]).uploadProgress, isNull);
  });

  test('follows a single attachment', () {
    final state = _sending([100]);
    _upload(state, 0, 0);
    expect(state.uploadProgress, 0);
    state.getAttachmentState('$_guid-0')!.updateUploadProgressInternal(0.4);
    expect(state.uploadProgress, closeTo(0.4, 1e-9));
  });

  test('weights attachments by size', () {
    final state = _sending([900, 100]);
    _upload(state, 0, 0);
    _upload(state, 1, 1);
    expect(state.uploadProgress, closeTo(0.1, 1e-9));
  });

  test('copes with unknown and zero sizes', () {
    final state = _sending([null, 0]);
    _upload(state, 0, 1);
    _upload(state, 1, 0);
    expect(state.uploadProgress, closeTo(0.5, 1e-9));
  });

  test('is null once the upload completes or fails', () {
    final state = _sending([100]);
    _upload(state, 0, 1);
    state.getAttachmentState('$_guid-0')!.updateTransferStateInternal(AttachmentTransferState.complete);
    expect(state.uploadProgress, isNull);

    final failed = _sending([100]);
    _upload(failed, 0, 0.5);
    failed.updateErrorInternal(22);
    expect(failed.uploadProgress, isNull);
  });
}
