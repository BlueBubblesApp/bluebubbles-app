import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder/message_upload_progress.dart';
import 'package:bluebubbles/app/state/attachment_state.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/app/state/message_state_scope.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

const _guid = 'temp-1';
const _attachmentGuid = '$_guid-0';

/// A message being sent with one attachment that isn't uploading yet.
MessageState _sending() {
  final state = MessageState(Message(guid: _guid, isFromMe: true, dateCreated: DateTime.now()));
  state.getOrCreateAttachmentState(_attachmentGuid, attachment: Attachment(guid: _attachmentGuid, totalBytes: 100));
  return state;
}

void _transfer(MessageState state, AttachmentTransferState transfer) =>
    state.getAttachmentState(_attachmentGuid)!.updateTransferStateInternal(transfer);

Widget _row(MessageState state, {bool withBar = true}) => MaterialApp(
  home: Align(
    alignment: Alignment.topRight,
    child: MessageStateScope(
      messageState: state,
      child: withBar ? const MessageUploadProgress() : const SizedBox.shrink(),
    ),
  ),
);

final _bar = find.byType(LinearProgressIndicator);
const _tick = Duration(milliseconds: 1);

void main() {
  setUpAll(() {
    GetIt.I.registerSingleton<SettingsService>(SettingsService()..settings = Settings());
  });

  testWidgets('the bar appears once the upload has run for the delay', (tester) async {
    final state = _sending();
    await tester.pumpWidget(_row(state));
    _transfer(state, AttachmentTransferState.uploading);
    await tester.pump();
    expect(_bar, findsNothing);

    await tester.pump(MessageUploadProgress.delay - _tick);
    expect(_bar, findsNothing);
    expect(tester.getSize(find.byType(MessageUploadProgress)).height, 0);

    await tester.pump(_tick);
    await tester.pumpAndSettle();
    expect(_bar, findsOneWidget);
    expect(tester.getSize(find.byType(MessageUploadProgress)).height, greaterThan(0));
  });

  testWidgets('an upload that finishes sooner never shows one', (tester) async {
    final state = _sending();
    await tester.pumpWidget(_row(state));
    _transfer(state, AttachmentTransferState.uploading);
    await tester.pump(MessageUploadProgress.delay - _tick);
    _transfer(state, AttachmentTransferState.complete);

    await tester.pump(MessageUploadProgress.delay * 2);
    expect(_bar, findsNothing);
  });

  testWidgets('a row built after the delay shows the bar at once', (tester) async {
    final state = _sending();
    await tester.pumpWidget(_row(state, withBar: false));
    _transfer(state, AttachmentTransferState.uploading);
    await tester.pump(MessageUploadProgress.delay);

    await tester.pumpWidget(_row(state));
    expect(_bar, findsOneWidget);
  });

  testWidgets('the bar goes when the upload completes', (tester) async {
    final state = _sending();
    await tester.pumpWidget(_row(state));
    _transfer(state, AttachmentTransferState.uploading);
    await tester.pump(MessageUploadProgress.delay);
    await tester.pumpAndSettle();
    expect(_bar, findsOneWidget);

    _transfer(state, AttachmentTransferState.complete);
    await tester.pumpAndSettle();
    expect(_bar, findsNothing);
    expect(tester.getSize(find.byType(MessageUploadProgress)).height, 0);
  });
}
