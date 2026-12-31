import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/message_holder/message_upload_progress.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/shared/transcript_metrics.dart';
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

/// The bar under a bubble [_bubbleWidth] wide, in a column laid out like a sent message's row.
Widget _row(MessageState state, {bool withBar = true}) => MaterialApp(
  home: Align(
    alignment: Alignment.topRight,
    child: MessageStateScope(
      messageState: state,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          const SizedBox(key: _bubble, width: _bubbleWidth, height: 40),
          if (withBar) const MessageUploadProgress(),
        ],
      ),
    ),
  ),
);

const _bubble = ValueKey('bubble');
const double _bubbleWidth = 300;

final _bar = find.byType(LinearProgressIndicator);
const _tick = Duration(milliseconds: 1);

double _barOpacity(WidgetTester tester) =>
    tester.widget<FadeTransition>(find.ancestor(of: _bar, matching: find.byType(FadeTransition)).first).opacity.value;

double _height(WidgetTester tester) => tester.getSize(find.byType(MessageUploadProgress)).height;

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
    expect(_height(tester), 0);

    await tester.pump(_tick);
    await tester.pumpAndSettle();
    expect(_bar, findsOneWidget);
    expect(_height(tester), greaterThan(0));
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
    expect(_height(tester), 0);
  });

  testWidgets('the bar fades in as its space opens', (tester) async {
    final state = _sending();
    await tester.pumpWidget(_row(state));
    _transfer(state, AttachmentTransferState.uploading);
    await tester.pump(MessageUploadProgress.delay);
    await tester.pump();

    var opacity = _barOpacity(tester);
    var height = _height(tester);
    expect(opacity, 0);
    expect(height, 0);
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
      expect(_barOpacity(tester), greaterThan(opacity));
      expect(_height(tester), greaterThan(height));
      opacity = _barOpacity(tester);
      height = _height(tester);
    }
    await tester.pumpAndSettle();
    expect(_barOpacity(tester), 1);
  });

  testWidgets('the bar fades out as its space closes when the upload completes', (tester) async {
    final state = _sending();
    await tester.pumpWidget(_row(state));
    _transfer(state, AttachmentTransferState.uploading);
    state.getAttachmentState(_attachmentGuid)!.updateUploadProgressInternal(0.6);
    await tester.pump(MessageUploadProgress.delay);
    await tester.pumpAndSettle();

    _transfer(state, AttachmentTransferState.complete);
    await tester.pump();
    var opacity = _barOpacity(tester);
    var height = _height(tester);
    expect(opacity, 1);
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.widget<LinearProgressIndicator>(_bar).value, 0.6);
      expect(_barOpacity(tester), lessThan(opacity));
      expect(_height(tester), lessThan(height));
      opacity = _barOpacity(tester);
      height = _height(tester);
    }
    await tester.pumpAndSettle();
    expect(_bar, findsNothing);
    expect(_height(tester), 0);
  });

  testWidgets('the bar stays under the trailing end of the bubble, clear of the tail, as it fades in and out', (
    tester,
  ) async {
    final state = _sending();
    await tester.pumpWidget(_row(state));
    final bubble = tester.getRect(find.byKey(_bubble));
    void expectByTheTail(String at) {
      final bar = tester.getRect(_bar);
      expect(bubble.right - bar.right, TranscriptMetrics.current.tailGutter + 6, reason: at);
      expect(bar.width, 48, reason: at);
      expect(bar.top, bubble.bottom + 4, reason: at);
    }

    _transfer(state, AttachmentTransferState.uploading);
    await tester.pump(MessageUploadProgress.delay);
    await tester.pump();
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
      expectByTheTail('fading in, frame $frame');
    }
    await tester.pumpAndSettle();
    expectByTheTail('shown');

    _transfer(state, AttachmentTransferState.complete);
    await tester.pump();
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
      expectByTheTail('fading out, frame $frame');
    }
  });

  testWidgets('progress moves the bar without restarting its fade', (tester) async {
    final state = _sending();
    await tester.pumpWidget(_row(state));
    _transfer(state, AttachmentTransferState.uploading);
    await tester.pump(MessageUploadProgress.delay);
    await tester.pumpAndSettle();

    state.getAttachmentState(_attachmentGuid)!.updateUploadProgressInternal(0.5);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(_bar, findsOneWidget);
    expect(_barOpacity(tester), 1);
  });
}
