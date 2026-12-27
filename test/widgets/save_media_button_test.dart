import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/save_media_button.dart';
import 'package:bluebubbles/app/state/message_state.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/filesystem/filesystem_service.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:universal_io/io.dart';

/// Keeps what would be written to the database.
class _Photo extends Attachment {
  _Photo({super.guid = 'photo', super.mimeType = 'image/png'}) : super(transferName: 'photo.png');

  Map<String, dynamic>? written;

  @override
  Future<Attachment> saveAsync(Message? message) async {
    written = metadata;
    return this;
  }
}

/// Saves nothing, and answers with [saves].
class _Attachments extends AttachmentsService {
  bool saves = true;
  int asked = 0;

  @override
  Future<bool> saveToDisk(PlatformFile file, {bool isAutoDownload = false, bool isDocument = false}) async {
    asked++;
    return saves;
  }
}

void main() {
  late _Attachments service;

  setUp(() {
    GetIt.I.registerSingleton(FilesystemService()..appDocDir = Directory.systemTemp);
    GetIt.I.registerSingleton(SettingsService()..settings = (Settings()..skin.value = Skins.iOS));
    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());
    AttachmentsSvc = service = _Attachments();
  });
  tearDown(GetIt.I.reset);

  Message message({bool fromMe = false}) => Message(guid: 'message', isFromMe: fromMe, hasAttachments: true);

  Future<void> pumpButton(WidgetTester tester, _Photo photo, {bool downloaded = true}) async {
    final state = MessageState(message());
    if (downloaded) {
      state.getOrCreateAttachmentState('photo', attachment: photo).resolvedFile.value = PlatformFile(
        name: 'photo.png',
        path: '/photo.png',
        size: 1,
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SaveMediaButton(
            messageState: state,
            part: MessagePart(part: 0, attachments: [photo]),
          ),
        ),
      ),
    );
  }

  test('is for a single received photo or video, on the iOS skin only', () {
    MessagePart part(List<String> types) => MessagePart(
      part: 0,
      attachments: [for (final type in types) _Photo(guid: type, mimeType: type)],
    );

    expect(SaveMediaButton.isFor(message(), part(['image/png'])), isTrue);
    expect(SaveMediaButton.isFor(message(), part(['video/mp4'])), isTrue);
    expect(SaveMediaButton.isFor(message(), part(['application/pdf'])), isFalse);
    expect(SaveMediaButton.isFor(message(), part(['image/png', 'image/jpeg'])), isFalse);
    expect(SaveMediaButton.isFor(message(), part([])), isFalse);
    expect(SaveMediaButton.isFor(message(fromMe: true), part(['image/png'])), isFalse);

    for (final skin in [Skins.Material, Skins.Samsung]) {
      SettingsSvc.settings.skin.value = skin;
      expect(SaveMediaButton.isFor(message(), part(['image/png'])), isFalse, reason: '$skin');
    }
  });

  testWidgets('saves the photo, then goes away for good', (tester) async {
    final photo = _Photo();
    await pumpButton(tester, photo);
    await tester.tap(find.byType(Icon));
    await tester.pumpAndSettle();

    expect(service.asked, 1);
    expect(find.byType(Icon), findsNothing);

    // As read back from the database in a later session
    final later = _Photo()..metadata = photo.written;
    expect(AttachmentsService().isSavedToDevice(later), isTrue);
  });

  testWidgets('stays when the save was backed out of', (tester) async {
    service.saves = false;
    final photo = _Photo();
    await pumpButton(tester, photo);
    await tester.tap(find.byType(Icon));
    await tester.pumpAndSettle();

    expect(service.asked, 1);
    expect(photo.written, isNull);
    expect(find.byType(Icon), findsOneWidget);
  });

  testWidgets("isn't there until the photo is downloaded, or once it was saved", (tester) async {
    await pumpButton(tester, _Photo(), downloaded: false);
    expect(find.byType(Icon), findsNothing);

    final saved = _Photo();
    await service.markSavedToDevice(saved);
    await pumpButton(tester, saved);
    expect(find.byType(Icon), findsNothing);
  });
}
