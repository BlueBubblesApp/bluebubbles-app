import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bluebubbles/app/layouts/conversation_details/widgets/contact_tile.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/message/attachment/contact_card.dart';
import 'package:bluebubbles/app/layouts/conversation_view/widgets/shared_contact_banner.dart';
import 'package:bluebubbles/app/layouts/settings/pages/contacts/contacts_management_controller.dart';
import 'package:bluebubbles/app/layouts/settings/pages/contacts/contacts_management_helpers.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/env_native.dart' as env_native;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/models/models.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EventDispatcher;
import 'package:get/get.dart';
import 'package:get_it/get_it.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _HelpersHost with ContactsManagementHelpersMixin {}

class _FakeContactServiceV2 extends ContactServiceV2 {
  Map<String, dynamic> nextSyncStats = {
    'affectedHandleIds': <int>[1, 2],
    'deviceContactCount': 15,
    'matchedContactCount': 8,
  };
  List<Map<String, dynamic>> nextAccounts = [
    {'name': 'alice@gmail.com', 'type': 'com.google', 'count': 12},
    {'name': 'alice@work.com', 'type': 'com.microsoft.office.outlook', 'count': 3},
  ];
  bool shouldThrowOnSync = false;
  int syncCalls = 0;

  @override
  Future<Map<String, dynamic>> syncContactsToHandlesWithStats() async {
    syncCalls++;
    if (shouldThrowOnSync) throw StateError('sync failed');
    return nextSyncStats;
  }

  @override
  Future<List<Map<String, dynamic>>> getAccountContactCounts() async => nextAccounts;
}

class _FakeNameAndPhotoSharingService extends NameAndPhotoSharingService {
  bool available = true;
  List<SharedNameAndPhoto> sharedItems = [];
  ({Uint8List? avatar})? nextOffer;
  bool shareResult = true;
  ContactPhotoUpdate photoUpdateResult = ContactPhotoUpdate.updated;

  final List<String> dismissedAdds = [];
  final List<String> dismissedPhotos = [];
  final List<String> dismissedShares = [];
  final List<String> openedAddForms = [];
  int loadCount = 0;

  @override
  bool isAvailableIn(Chat chat) => available;

  @override
  Future<({Uint8List? avatar})?> shareOffer(Chat chat) async => nextOffer;

  @override
  Stream<SharedNameAndPhoto> sharedWithYouIn(Chat chat) async* {
    loadCount++;
    for (final item in List<SharedNameAndPhoto>.of(sharedItems)) {
      yield item;
    }
  }

  @override
  void dismissAdd(SharedNameAndPhoto shared) => dismissedAdds.add(shared.handle.address);

  @override
  Future<void> dismissPhoto(SharedNameAndPhoto shared) async => dismissedPhotos.add(shared.handle.address);

  @override
  void dismissShare(Chat chat) => dismissedShares.add(chat.guid);

  @override
  Future<bool> shareYours(Chat chat) async => shareResult;

  @override
  Future<void> openAddContactForm(SharedNameAndPhoto shared) async => openedAddForms.add(shared.handle.address);

  @override
  Future<ContactPhotoUpdate> savePhoto(SharedNameAndPhoto shared) async => photoUpdateResult;
}

class _InMemoryMediaStore implements MediaStore {
  final Map<String, Uint8List> _cache = {};

  @override
  Future<Uint8List?> readFileBytes({Uint8List? bytes, String? localPath}) async => bytes;

  @override
  Future<void> writeCachedAsset(MediaCacheNamespace namespace, String key, Uint8List bytes) async {
    _cache['${namespace.key}/$key'] = bytes;
  }

  @override
  Future<Uint8List?> readCachedAsset(MediaCacheNamespace namespace, String key) async => _cache['${namespace.key}/$key'];

  @override
  Future<bool> hasCachedAsset(MediaCacheNamespace namespace, String key) async =>
      _cache.containsKey('${namespace.key}/$key');

  @override
  Future<void> deleteCachedAsset(MediaCacheNamespace namespace, String key) async =>
      _cache.remove('${namespace.key}/$key');

  @override
  Future<void> clearNamespace(MediaCacheNamespace namespace) async =>
      _cache.removeWhere((k, _) => k.startsWith('${namespace.key}/'));

  @override
  Future<void> clearMemoryCache() async => _cache.clear();

  @override
  int get memoryCacheBytes => _cache.values.fold(0, (sum, b) => sum + b.length);

  @override
  int get memoryCacheEntryCount => _cache.length;

  @override
  AttachmentSource? resolveAttachmentSource(
    Attachment attachment, {
    bool preferConverted = false,
    int? previewQuality,
    String? serverApiRoot,
    String? authGuid,
  }) => null;

  @override
  ImageProvider<Object>? resolveImageProvider(
    Attachment attachment, {
    bool preferConverted = false,
    int? previewQuality,
    String? serverApiRoot,
    String? authGuid,
  }) => null;

  @override
  ImageProvider<Object>? imageProviderFor({
    Uint8List? bytes,
    String? localPath,
    Attachment? attachment,
    bool preferConverted = false,
  }) => bytes != null ? MemoryImage(bytes) : null;

  @override
  Future<String?> saveOrDownloadFile({
    required String fileName,
    Uint8List? bytes,
    String? sourceLocalPath,
    Uri? remoteUrl,
    String? mimeType,
  }) async => null;
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

// Minimal valid 1x1 transparent PNG for MemoryImage in widget tests
final Uint8List _kTransparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

Widget _wrapApp(Widget child) {
  return GetMaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.light(useMaterial3: true),
    home: Scaffold(body: child),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsService settingsSvc;
  late HandleService handleSvc;
  late EventDispatcher eventDispatcher;
  late _FakeContactServiceV2 fakeContactsSvc;
  late _FakeNameAndPhotoSharingService fakeSharingSvc;

  setUp(() async {
    Get.testMode = true;
    Get.reset();
    await GetIt.I.reset();
    env_native.isIsolateOverride = true;
    setCapabilitiesForTesting(PlatformCapabilities.macOS());

    GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

    final prefsSvc = await _initMockPrefs();
    GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

    settingsSvc = SettingsService()..settings = Settings();
    settingsSvc.initCompleted.complete();
    settingsSvc.settings.skin.value = Skins.Material;
    settingsSvc.settings.redactedMode.value = false;
    settingsSvc.settings.hideContactInfo.value = false;
    settingsSvc.settings.generateFakeAvatars.value = false;
    GetIt.I.registerSingleton<SettingsService>(settingsSvc);

    await Database.init(testOverride: AppDatabase.inMemory());

    GetIt.I.registerSingleton<FilesystemService>(FilesystemService());
    GetIt.I.registerSingleton<MediaStore>(_InMemoryMediaStore());
    GetIt.I.registerSingleton<ThemesService>(ThemesService());

    handleSvc = HandleService()..init();
    GetIt.I.registerSingleton<HandleService>(handleSvc);

    eventDispatcher = EventDispatcher();
    GetIt.I.registerSingleton<EventDispatcher>(eventDispatcher);

    fakeContactsSvc = _FakeContactServiceV2();
    GetIt.I.registerSingleton<ContactServiceV2>(fakeContactsSvc);

    fakeSharingSvc = _FakeNameAndPhotoSharingService();
    GetIt.I.registerSingleton<NameAndPhotoSharingService>(fakeSharingSvc);
  });

  tearDown(() async {
    handleSvc.close();
    await Database.close();
    setCapabilitiesForTesting(null);
    env_native.isIsolateOverride = false;
    await GetIt.I.reset();
    Get.reset();
  });

  group('ContactsManagementHelpersMixin', () {
    final helpers = _HelpersHost();

    test('maps every PermissionStatus to accurate user-facing label and description', () {
      expect(helpers.permissionStatusLabel(PermissionStatus.granted), 'Granted');
      expect(helpers.permissionStatusLabel(PermissionStatus.permanentlyDenied), 'Permanently Denied');
      expect(helpers.permissionStatusLabel(PermissionStatus.restricted), 'Restricted');
      expect(helpers.permissionStatusLabel(PermissionStatus.denied), 'Not Granted');
      expect(helpers.permissionStatusLabel(PermissionStatus.limited), 'Not Granted');

      expect(helpers.permissionStatusDescription(PermissionStatus.granted), contains('can read'));
      expect(helpers.permissionStatusDescription(PermissionStatus.permanentlyDenied), contains('system Settings'));
      expect(helpers.permissionStatusDescription(PermissionStatus.denied), contains('Grant access'));
    });

    test('extracts account labels/counts with null-safe fallbacks', () {
      expect(helpers.accountLabel({'name': 'alice@gmail.com', 'count': 42}), 'alice@gmail.com');
      expect(helpers.accountCount({'name': 'alice@gmail.com', 'count': 42}), 42);
      expect(helpers.accountLabel({}), 'Unknown account');
      expect(helpers.accountCount({}), 0);
    });

    test('accountIcon enforces specific-before-generic prefix priority and case-insensitive matching', () {
      // Google Meet (tachyon) MUST NOT be swallowed by generic com.google
      expect(
        helpers.accountIcon({'type': 'com.google.android.apps.tachyon'}).icon,
        Icons.duo_rounded,
      );
      expect(helpers.accountIcon({'type': 'com.google'}).icon, Icons.g_mobiledata_rounded);

      // Outlook MUST NOT be swallowed by generic com.microsoft
      expect(helpers.accountIcon({'type': 'com.microsoft.office.outlook'}).icon, Icons.mail_rounded);
      expect(helpers.accountIcon({'type': 'com.microsoft.teams'}).icon, Icons.mail_lock_rounded);

      // Case-insensitive matching & other providers
      expect(helpers.accountIcon({'type': 'COM.WHATSAPP'}).icon, Icons.chat_rounded);
      expect(helpers.accountIcon({'type': 'org.thoughtcrime.securesms'}).icon, Icons.forum_rounded);
      expect(helpers.accountIcon({'type': 'org.telegram.messenger'}).icon, Icons.telegram_rounded);
      expect(helpers.accountIcon({'type': 'vnd.sec.contact.phone'}).icon, Icons.smartphone_rounded);

      // Unknown / missing type falls back to generic person icon
      final fallback = helpers.accountIcon({'type': 'com.example.unknown'});
      expect(fallback.icon, Icons.person_outline_rounded);
      expect(fallback.color, Colors.blueGrey);
      expect(helpers.accountIcon({}).icon, Icons.person_outline_rounded);
    });
  });

  group('ContactsManagementController', () {
    test('initializes selection from settings, matches accounts strictly by name+type, and persists updates', () async {
      settingsSvc.settings.contactSyncAccountName.value = 'alice@gmail.com';
      settingsSvc.settings.contactSyncAccountType.value = 'com.google';

      final controller = Get.put(ContactsManagementController());

      expect(controller.selectedAccountName.value, 'alice@gmail.com');
      expect(controller.selectedAccountType.value, 'com.google');
      expect(controller.isAccountSelected(null), isFalse);
      expect(controller.isAccountSelected({'name': 'alice@gmail.com', 'type': 'com.google'}), isTrue);
      // Same email under a different account type must NOT match
      expect(controller.isAccountSelected({'name': 'alice@gmail.com', 'type': 'com.microsoft'}), isFalse);

      // Switch to Outlook account -> persists to settings and runs contact sync
      await controller.selectAccount({'name': 'alice@work.com', 'type': 'com.microsoft.office.outlook'});
      expect(settingsSvc.settings.contactSyncAccountName.value, 'alice@work.com');
      expect(settingsSvc.settings.contactSyncAccountType.value, 'com.microsoft.office.outlook');
      expect(controller.lastDeviceContactCount.value, 15);
      expect(controller.lastMatchedContactCount.value, 8);
      expect(controller.lastAffectedHandleCount.value, 2);
      expect(controller.syncing.value, isFalse);
      expect(fakeContactsSvc.syncCalls, 1);

      // Switch back to "All accounts" (null)
      await controller.selectAccount(null);
      expect(controller.isAccountSelected(null), isTrue);
      expect(settingsSvc.settings.contactSyncAccountName.value, isNull);
      expect(settingsSvc.settings.contactSyncAccountType.value, isNull);
      expect(fakeContactsSvc.syncCalls, 2);
    });

    test('refreshContactsNow always resets syncing to false even when sync throws', () async {
      final controller = Get.put(ContactsManagementController());
      fakeContactsSvc.shouldThrowOnSync = true;

      await expectLater(controller.refreshContactsNow(), throwsStateError);
      expect(controller.syncing.value, isFalse);
    });
  });

  group('ContactCard widget', () {
    testWidgets('parses valid vCard bytes in-memory and displays contact name & initials', (tester) async {
      const vcard = '''BEGIN:VCARD
VERSION:3.0
N:Doe;Jane;;;
FN:Jane Doe
TEL;type=CELL:+1 (415) 555-2671
END:VCARD''';
      final bytes = Uint8List.fromList(utf8.encode(vcard));
      final file = PlatformFile(name: 'jane.vcf', size: bytes.length, bytes: bytes);
      final attachment = Attachment(guid: 'att-vcf-1', transferName: 'jane.vcf', mimeType: 'text/vcard');

      await tester.pumpWidget(_wrapApp(ContactCard(file: file, attachment: attachment)));
      await tester.pumpAndSettle();

      expect(find.text('Jane Doe'), findsOneWidget);
    });

    testWidgets('displays company name for company-only business vCard', (tester) async {
      const vcard = '''BEGIN:VCARD
VERSION:3.0
ORG:BlueBubbles LLC;
TEL;type=WORK:1-800-555-0199
END:VCARD''';
      final bytes = Uint8List.fromList(utf8.encode(vcard));
      final file = PlatformFile(name: 'biz.vcf', size: bytes.length, bytes: bytes);
      final attachment = Attachment(guid: 'att-vcf-2', transferName: 'biz.vcf', mimeType: 'text/vcard');

      await tester.pumpWidget(_wrapApp(ContactCard(file: file, attachment: attachment)));
      await tester.pumpAndSettle();

      expect(find.text('BlueBubbles LLC'), findsOneWidget);
    });

    testWidgets('falls back to "Invalid Contact" when vCard payload is malformed', (tester) async {
      final bytes = Uint8List.fromList(utf8.encode('not a valid vcard'));
      final file = PlatformFile(name: 'broken.vcf', size: bytes.length, bytes: bytes);
      final attachment = Attachment(guid: 'att-vcf-3', transferName: 'broken.vcf', mimeType: 'text/vcard');

      await tester.pumpWidget(_wrapApp(ContactCard(file: file, attachment: attachment)));
      await tester.pumpAndSettle();

      expect(find.text('Invalid Contact'), findsOneWidget);
    });
  });

  group('SharedContactBanner widget', () {
    testWidgets('renders single new contact card, handles Add & dismiss, and hides when redacted', (tester) async {
      final handle = Handle(id: 1, address: '+14155552671', formattedAddress: '+1 415-555-2671');
      final chat = Chat(id: 1, guid: 'iMessage;-;+14155552671', chatIdentifier: '+14155552671', style: 45, handles: [handle]);
      fakeSharingSvc.sharedItems = [SharedNameAndPhoto(handle, 'Jane Doe', null)];

      await tester.pumpWidget(_wrapApp(SharedContactBanner(chat: chat)));
      await tester.pumpAndSettle();

      expect(find.text('New contact information'), findsOneWidget);
      expect(find.text('Jane Doe'), findsOneWidget);
      expect(find.text('Add to Contacts'), findsOneWidget);

      // Enabling redactedMode + hideContactInfo hides the banner immediately
      settingsSvc.settings.redactedMode.value = true;
      settingsSvc.settings.hideContactInfo.value = true;
      await tester.pump();
      expect(find.text('New contact information'), findsNothing);

      // Disabling redactedMode restores it
      settingsSvc.settings.redactedMode.value = false;
      await tester.pump();
      expect(find.text('New contact information'), findsOneWidget);

      // Dismissing removes the card and records dismissal
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.text('New contact information'), findsNothing);
      expect(fakeSharingSvc.dismissedAdds, ['+14155552671']);
    });

    testWidgets('collapses 2+ people into summary banner with View/Hide toggle and reacts to unhide event', (tester) async {
      final h1 = Handle(id: 1, address: '+14155550001');
      final h2 = Handle(
        id: 2,
        address: '+14155550002',
        contacts: [ContactV2(displayName: 'Bob Ross', firstName: 'Bob', nativeContactId: 'nat-bob', isNative: true)],
      );
      final groupChat = Chat(id: 2, guid: 'iMessage;+;chat123', chatIdentifier: 'chat123', style: 43, handles: [h1, h2]);
      fakeSharingSvc.sharedItems = [
        SharedNameAndPhoto(h1, 'Alice Smith', null),
        SharedNameAndPhoto(h2, null, _kTransparentPng),
      ];
      fakeSharingSvc.nextOffer = (avatar: null);

      await tester.pumpWidget(_wrapApp(SharedContactBanner(chat: groupChat)));
      await tester.pumpAndSettle();

      // Summary card collapsed by default + share offer visible
      expect(find.text('2 people updated contact information'), findsOneWidget);
      expect(find.text('View'), findsOneWidget);
      expect(find.text('Alice Smith'), findsNothing);
      expect(find.text('Share your name and photo?'), findsOneWidget);

      // Expanding reveals both individual cards (including group-specific photo title)
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();
      expect(find.text('Hide'), findsOneWidget);
      expect(find.text('Alice Smith'), findsOneWidget);
      expect(find.text('New photo available from Bob'), findsOneWidget);

      // Emitting unhide event for another chat is ignored; emitting for this chat reloads
      final loadsBefore = fakeSharingSvc.loadCount;
      eventDispatcher.emit('shared-contacts-unhidden', 'iMessage;+;other');
      await tester.pumpAndSettle();
      expect(fakeSharingSvc.loadCount, loadsBefore);

      eventDispatcher.emit('shared-contacts-unhidden', groupChat.guid);
      await tester.pumpAndSettle();
      expect(fakeSharingSvc.loadCount, loadsBefore + 1);
    });
  });

  group('ContactTile widget', () {
    testWidgets('renders linked contact name & formatted address, and omits subtitle for unlinked handle', (tester) async {
      final linkedHandle = Handle(
        id: 10,
        address: '+447911123456',
        formattedAddress: '+44 7911 123456',
        contacts: [
          ContactV2(
            id: 1,
            displayName: 'Oliver Twist',
            firstName: 'Oliver',
            lastName: 'Twist',
            nativeContactId: 'nat-10',
            isNative: true,
            addresses: ['+447911123456'],
          ),
        ],
      );
      final unlinkedShortCode = Handle(id: 11, address: '22000', formattedAddress: '22000', service: 'SMS');
      final chat = Chat(
        id: 1,
        guid: 'iMessage;+;group1',
        chatIdentifier: 'group1',
        style: 43,
        handles: [linkedHandle, unlinkedShortCode],
      );

      await tester.pumpWidget(
        _wrapApp(
          Column(
            children: [
              ContactTile(handle: linkedHandle, chat: chat, canBeRemoved: false),
              ContactTile(handle: unlinkedShortCode, chat: chat, canBeRemoved: false),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Linked contact renders name in RichText and formatted address as subtitle
      expect(find.text('+44 7911 123456'), findsOneWidget);
      final richTexts = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((w) => w.text.toPlainText())
          .toList();
      expect(richTexts, contains('Oliver Twist'));
      expect(richTexts, contains('22000'));

      // Unlinked short code has no duplicate subtitle Text('22000')
      expect(find.text('22000'), findsNothing);
    });
  });
}
