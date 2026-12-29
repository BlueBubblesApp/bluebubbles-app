import 'dart:convert';
import 'dart:typed_data';

import 'package:bluebubbles/app/state/handle_state.dart';
import 'package:bluebubbles/database/database.dart';
import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/env_native.dart' as env_native;
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/actions/contact_v2_actions.dart';
import 'package:bluebubbles/services/backend/actions/handle_actions.dart';
import 'package:bluebubbles/services/network/api/contact_api.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

typedef _AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this._handler);

  _AdapterHandler _handler;

  set handler(_AdapterHandler next) => _handler = next;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

Future<SharedPreferencesService> _initMockPrefs() async {
  SharedPreferences.setMockInitialValues({});
  SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
  final svc = SharedPreferencesService();
  await svc.init();
  return svc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ContactV2 - name parsing, display names, initials & serialization', () {
    test('computedDisplayName handles structured names, whitespace, nickname priority & company-only contacts', () {
      // Full structured name with prefix/middle/suffix: computedDisplayName uses first + last when no nickname
      final drJane = ContactV2(
        displayName: 'Dr. Jane M. Doe Jr.',
        nativeContactId: 'c-dr',
        namePrefix: 'Dr.',
        firstName: 'Jane',
        middleName: 'M.',
        lastName: 'Doe',
        nameSuffix: 'Jr.',
      );
      expect(drJane.computedDisplayName, 'Jane Doe');
      expect(drJane.initials, 'JD');

      // Nickname wins over first + last; whitespace-only nickname falls through
      expect(
        ContactV2(
          displayName: 'Jane Doe',
          nativeContactId: 'c-nick',
          nickname: '  Janie  ',
          firstName: 'Jane',
          lastName: 'Doe',
        ).computedDisplayName,
        'Janie',
      );
      expect(
        ContactV2(
          displayName: 'Jane Doe',
          nativeContactId: 'c-blank-nick',
          nickname: '   ',
          firstName: 'Jane ',
          lastName: ' Doe',
        ).computedDisplayName,
        'Jane Doe',
      );

      // First-only and last-only
      expect(ContactV2(displayName: '', nativeContactId: 'c-f', firstName: 'Cher').computedDisplayName, 'Cher');
      expect(ContactV2(displayName: '', nativeContactId: 'c-l', lastName: 'Bono').computedDisplayName, 'Bono');

      // Company-only business contact
      final biz = ContactV2(displayName: '', nativeContactId: 'c-biz', company: 'Acme Corp');
      expect(biz.computedDisplayName, 'Acme Corp');
      expect(biz.initials, 'AC');

      // Empty/whitespace everything
      final blank = ContactV2(displayName: '   ', nativeContactId: 'c-blank');
      expect(blank.computedDisplayName, '   ');
      expect(blank.initials, isNull);
    });

    test('initials handles hyphenated, apostrophe, emoji, accented Unicode, CJK & RTL names accurately', () {
      // Hyphenated & apostrophe names
      expect(
        ContactV2(displayName: "Pat O'Connor", nativeContactId: '1', firstName: 'Pat', lastName: "O'Connor").initials,
        'PO',
      );
      expect(
        ContactV2(
          displayName: 'Jean-Luc Picard',
          nativeContactId: '2',
          firstName: 'Jean-Luc',
          lastName: 'Picard',
        ).initials,
        'JP',
      );

      // Emoji prefix / emoji-only
      expect(ContactV2(displayName: '🎉 Mom', nativeContactId: '3').initials, 'M');
      expect(ContactV2(displayName: '🎉 Jane Doe', nativeContactId: '4').initials, 'JD');
      expect(ContactV2(displayName: '🎉 🎊', nativeContactId: '5').initials, isNull);

      // Accented Latin (must NOT skip leading accented character!)
      expect(ContactV2(displayName: 'Élodie', nativeContactId: '6').initials, 'É');
      expect(
        ContactV2(displayName: 'Álvaro Óscar', nativeContactId: '7', firstName: 'Álvaro', lastName: 'Óscar').initials,
        'ÁÓ',
      );
      expect(
        ContactV2(displayName: 'José García', nativeContactId: '8', firstName: 'José', lastName: 'García').initials,
        'JG',
      );

      // CJK & RTL scripts
      expect(ContactV2(displayName: '田中 太郎', nativeContactId: '9').initials, '田太');
      expect(ContactV2(displayName: 'محمد علي', nativeContactId: '10').initials, 'مع');
    });

    test('dbPhoneNumbers / dbEmailAddresses JSON round-trip and toServerMap payload', () {
      final c = ContactV2(
        displayName: 'Jane Doe',
        nativeContactId: '42',
        firstName: 'Jane',
        lastName: 'Doe',
        phoneNumbers: [
          const ContactPhone(number: '+14155552671', label: 'mobile'),
          const ContactPhone(number: '+447911123456', label: 'work'),
        ],
        emailAddresses: [
          const ContactEmail(address: 'jane@acme.com', label: 'work'),
          const ContactEmail(address: 'jane@home.org', label: 'home'),
        ],
      );

      final phonesJson = c.dbPhoneNumbers;
      final emailsJson = c.dbEmailAddresses;
      expect(phonesJson, isNotNull);
      expect(emailsJson, isNotNull);

      final restored = ContactV2(displayName: 'Jane Doe', nativeContactId: '42')
        ..dbPhoneNumbers = phonesJson
        ..dbEmailAddresses = emailsJson;
      expect(restored.phoneNumbers, c.phoneNumbers);
      expect(restored.emailAddresses, c.emailAddresses);

      // Empty lists serialize to null and deserialize back to []
      final empty = ContactV2(displayName: 'Empty', nativeContactId: '0');
      expect(empty.dbPhoneNumbers, isNull);
      expect(empty.dbEmailAddresses, isNull);
      empty.dbPhoneNumbers = null;
      empty.dbEmailAddresses = null;
      expect(empty.phoneNumbers, isEmpty);
      expect(empty.emailAddresses, isEmpty);

      // toServerMap scopes externalId with deviceId to avoid multi-device collisions
      expect(c.toServerMap(deviceId: 'pixel-9'), {
        'externalId': 'pixel-9:42',
        'displayName': 'Jane Doe',
        'firstName': 'Jane',
        'lastName': 'Doe',
        'phoneNumbers': ['+14155552671', '+447911123456'],
        'emails': ['jane@acme.com', 'jane@home.org'],
      });
    });
  });

  group('Handle - displayName, shortName, reactionDisplayName, initials, merge & serialization', () {
    test('prioritizes native contacts for displayName & initials and handles multi-contact fallbacks', () {
      final serverNoPhoto = ContactV2(
        displayName: 'Robert',
        nativeContactId: 'srv-1',
        isNative: false,
        firstName: 'Robert',
      );
      final nativeWithPhoto = ContactV2(
        displayName: 'Robert Smith',
        nativeContactId: 'nat-1',
        isNative: true,
        firstName: 'Robert',
        lastName: 'Smith',
        avatarPath: '/avatars/robert.jpg',
      );
      final blankServer = ContactV2(displayName: '', nativeContactId: 'srv-blank', isNative: false);

      // Native initials match native displayName even when server contact comes first
      final h = Handle(address: '+15551234567', contacts: [serverNoPhoto, nativeWithPhoto]);
      expect(h.displayName, 'Robert Smith');
      expect(h.initials, 'RS');
      expect(h.shortName, 'Robert');

      // Blank first contact falls through to second named contact
      final h2 = Handle(address: '+15551234567', contacts: [blankServer, serverNoPhoto]);
      expect(h2.displayName, 'Robert');
      expect(h2.reactionDisplayName, 'Robert');
      expect(h2.initials, 'R');

      // HandleState resolves avatar from whichever linked contact has one
      GetIt.I.registerSingleton<SettingsService>(SettingsService()..settings = Settings());
      addTearDown(() async {
        if (GetIt.I.isRegistered<SettingsService>()) GetIt.I.unregister<SettingsService>();
      });
      final state = HandleState(h);
      expect(state.avatarPath.value, '/avatars/robert.jpg');
    });

    test('handles unlinked phone, extension, short code, alphanumeric sender, email & urn:biz accurately', () {
      // Unlinked phone & extension -> null initials (never "E" from "ext.")
      final extHandle = Handle(address: '+1 555-123-4567 ext. 89');
      expect(extHandle.displayName, '+1 555-123-4567 ext. 89');
      expect(extHandle.initials, isNull);

      // Short code -> verbatim displayName, null initials
      final shortHandle = Handle(address: '22000');
      expect(shortHandle.displayName, '22000');
      expect(shortHandle.shortName, '22000');
      expect(shortHandle.initials, isNull);

      // Alphanumeric sender -> verbatim displayName, first letter initial
      final alphaHandle = Handle(address: 'FedEx');
      expect(alphaHandle.displayName, 'FedEx');
      expect(alphaHandle.initials, 'F');

      // Email -> trimmed address, initials from local part
      final emailHandle = Handle(address: '  alice-smith@example.com  ');
      expect(emailHandle.displayName, 'alice-smith@example.com');
      expect(emailHandle.initials, 'AS');

      // Business chat (case-insensitive)
      final bizHandle = Handle(address: 'URN:BIZ:abc-123');
      expect(bizHandle.displayName, 'Business');
      expect(bizHandle.reactionDisplayName, 'Business');
      expect(bizHandle.initials, isNull);
    });

    test('shortName splits multi-word contact names on first space and preserves unlinked addresses', () {
      final hContact = Handle(
        address: '+15551234567',
        contacts: [ContactV2(displayName: 'Mary Jane Watson', nativeContactId: 'c1')],
      );
      expect(hContact.shortName, 'Mary');

      final hUnlinked = Handle(address: '+15551234567', formattedAddress: '+1 555-123-4567');
      expect(hUnlinked.shortName, '+1 555-123-4567');
    });

    test('constructor, fromMap, toMap & merge preserve service defaults, ROWID fallback & scalar overrides', () {
      // Empty service defaults to iMessage and synthesizes uniqueAddressAndService
      final hEmptyService = Handle(address: '+15551112222', service: '');
      expect(hEmptyService.service, 'iMessage');
      expect(hEmptyService.uniqueAddressAndService, '+15551112222/iMessage');

      // Server payload with ROWID and omitted originalROWID preserves ROWID as originalROWID
      final fromServer = Handle.fromMap({
        'ROWID': 77,
        'address': '+15553334444',
        'service': 'SMS',
        'country': 'US',
      });
      expect(fromServer.id, 77);
      expect(fromServer.originalROWID, 77);
      expect(fromServer.uniqueAddressAndService, '+15553334444/SMS');

      final roundTripped = Handle.fromMap(fromServer.toMap());
      expect(roundTripped, equals(fromServer));

      // merge fills missing fields from handle2 without overwriting non-empty handle1 values
      final h1 = Handle(address: '+15551112222', color: '#112233', defaultPhone: '');
      final h2 = Handle(
        id: 5,
        originalROWID: 99,
        address: '+15551112222',
        color: '#999999',
        country: 'US',
        formattedAddress: '+1 555-111-2222',
        defaultPhone: '+15551112222',
        defaultEmail: 'a@b.com',
      );
      final merged = Handle.merge(h1, h2);
      expect(merged.id, 5);
      expect(merged.originalROWID, 99);
      expect(merged.color, '#112233');
      expect(merged.country, 'US');
      expect(merged.formattedAddress, '+1 555-111-2222');
      expect(merged.defaultPhone, '+15551112222');
      expect(merged.defaultEmail, 'a@b.com');
    });
  });

  group('AttachmentsService.parseAppleContact (vCard 3.0 & 4.0)', () {
    late AttachmentsService svc;

    setUp(() {
      svc = AttachmentsService();
    });

    test('parses Apple iOS vCard 3.0 with 5-part N, ORG, NICKNAME, multiple TEL/EMAIL & itemN.X-ABLabel', () {
      const vcard = '''BEGIN:VCARD
VERSION:3.0
PRODID:-//Apple Inc.//iPhone OS 17.0//EN
N:Doe;Jane;Marie;Dr.;Jr.
FN:Dr. Jane M. Doe Jr.
ORG:Acme\\, Corp.;Engineering
NICKNAME:Janie
TEL;type=CELL;type=VOICE;type=pref:+1 (415) 555-2671
item1.TEL;type=pref:+44 7911 123456
item1.X-ABLabel:UK Mobile
item2.TEL:+1 800-555-0199
item2.X-ABLabel:_\$!<Work>!\$_
EMAIL;type=INTERNET;type=WORK;type=pref:Jane@Acme.com
EMAIL;type=INTERNET;type=HOME:jane.personal@example.com
END:VCARD''';

      final c = svc.parseAppleContact(vcard);
      expect(c.displayName, 'Dr. Jane M. Doe Jr.');
      expect(c.firstName, 'Jane');
      expect(c.lastName, 'Doe');
      expect(c.middleName, 'Marie');
      expect(c.namePrefix, 'Dr.');
      expect(c.nameSuffix, 'Jr.');
      expect(c.nickname, 'Janie');
      expect(c.company, 'Acme, Corp.');

      expect(c.phoneNumbers, [
        const ContactPhone(number: '+1 (415) 555-2671', label: 'cell'),
        const ContactPhone(number: '+44 7911 123456', label: 'UK Mobile'),
        const ContactPhone(number: '+1 800-555-0199', label: 'Work'),
      ]);
      expect(c.emailAddresses, [
        const ContactEmail(address: 'Jane@Acme.com', label: 'work'),
        const ContactEmail(address: 'jane.personal@example.com', label: 'home'),
      ]);
      expect(
        c.addresses,
        containsAll(['+14155552671', '+447911123456', '+18005550199', 'jane@acme.com', 'jane.personal@example.com']),
      );
      expect(c.hasMatchingAddress('+447911123456'), isTrue);
      expect(c.hasMatchingAddress('JANE@ACME.COM'), isTrue);
    });

    test('parses vCard 4.0 with URI tel:/mailto: values, comma-separated types & empty N components as null', () {
      const vcard4 = '''BEGIN:VCARD
VERSION:4.0
FN:José García
N:García;José;;;
TEL;TYPE="work,voice";VALUE=uri:tel:+1-555-555-1234
TEL;TYPE=home:+1-555-555-9999
EMAIL;TYPE=work:mailto:jose@example.com
END:VCARD''';

      final c = svc.parseAppleContact(vcard4);
      expect(c.displayName, 'José García');
      expect(c.firstName, 'José');
      expect(c.lastName, 'García');
      expect(c.middleName, isNull);
      expect(c.namePrefix, isNull);
      expect(c.nameSuffix, isNull);
      expect(c.phoneNumbers, [
        const ContactPhone(number: '+1-555-555-1234', label: 'work'),
        const ContactPhone(number: '+1-555-555-9999', label: 'home'),
      ]);
      expect(c.emailAddresses, [const ContactEmail(address: 'jose@example.com', label: 'work')]);
    });

    test('parses company-only business vCard and vCard missing FN using fallback chain', () {
      const bizCard = '''BEGIN:VCARD
VERSION:3.0
ORG:BlueBubbles LLC;
TEL;type=WORK:1-800-555-0199
END:VCARD''';
      final biz = svc.parseAppleContact(bizCard);
      expect(biz.displayName, 'BlueBubbles LLC');
      expect(biz.company, 'BlueBubbles LLC');
      expect(biz.computedDisplayName, 'BlueBubbles LLC');
      expect(biz.initials, 'BL');
      expect(biz.phoneNumbers.single.number, '1-800-555-0199');

      const missingFn = '''BEGIN:VCARD
VERSION:3.0
N:Smith;Alice;;;
TEL:+15551234567
END:VCARD''';
      final alice = svc.parseAppleContact(missingFn);
      expect(alice.displayName, 'Alice Smith');
      expect(alice.firstName, 'Alice');
      expect(alice.lastName, 'Smith');

      const minimal = '''BEGIN:VCARD
VERSION:3.0
TEL:+15550001111
END:VCARD''';
      final unknown = svc.parseAppleContact(minimal);
      expect(unknown.displayName, 'Unknown');
      expect(unknown.phoneNumbers.single.number, '+15550001111');
    });

    test('throws FormatException cleanly on empty, leading-space, or malformed vCard inputs', () {
      expect(() => svc.parseAppleContact(''), throwsFormatException);
      expect(() => svc.parseAppleContact('   \n  not a vcard'), throwsFormatException);
      expect(() => svc.parseAppleContact('BEGIN:VCARD\nFN:Truncated'), throwsFormatException);
    });
  });

  group('ContactV2Actions & HandleActions (in-memory Drift)', () {
    late SettingsService settingsSvc;
    late HandleService handleSvc;
    late HttpService httpSvc;
    late _FakeHttpAdapter adapter;

    setUp(() async {
      Get.testMode = true;
      Get.reset();
      await GetIt.I.reset();
      env_native.isIsolateOverride = true;
      // Non-native-contacts capability exercises the deterministic server-contact sync pipeline
      setCapabilitiesForTesting(PlatformCapabilities.web());

      GetIt.I.registerSingleton<BaseLogger>(BaseLogger());

      final prefsSvc = await _initMockPrefs();
      GetIt.I.registerSingleton<SharedPreferencesService>(prefsSvc);

      settingsSvc = SettingsService()..settings = Settings();
      settingsSvc.settings.serverAddress.value = 'https://bb.test.local:1234';
      settingsSvc.settings.guidAuthKey.value = 'test-pass';
      settingsSvc.settings.finishedSetup.value = true;
      settingsSvc.initCompleted.complete();
      GetIt.I.registerSingleton<SettingsService>(settingsSvc);

      await Database.init(testOverride: AppDatabase.inMemory());

      handleSvc = HandleService()..init();
      GetIt.I.registerSingleton<HandleService>(handleSvc);

      adapter = _FakeHttpAdapter((_) async => _json({'status': 200, 'data': []}));
      httpSvc = HttpService();
      httpSvc.dio = Dio();
      httpSvc.dio.httpClientAdapter = adapter;
      httpSvc.contact = ContactApi(httpSvc);
      GetIt.I.registerSingleton<HttpService>(httpSvc);
    });

    tearDown(() async {
      handleSvc.close();
      await Database.close();
      setCapabilitiesForTesting(null);
      env_native.isIsolateOverride = false;
      await GetIt.I.reset();
      Get.reset();
    });

    test('matches local, E.164, international trunk-prefix & case-insensitive email variants without false positives', () async {
      // Seed diverse handles in Drift
      final hUsE164 = await HandleRepo.upsertHandle(Handle(address: '+14155552671', service: 'iMessage', country: 'US'));
      final hUkE164 = await HandleRepo.upsertHandle(Handle(address: '+447488874111', service: 'iMessage', country: 'GB'));
      final hEmail = await HandleRepo.upsertHandle(Handle(address: 'alice@example.com', service: 'iMessage'));

      // Cross-country collision trap: Maine US (+1 207-946-0958) vs London UK (+44 20 7946 0958) share "2079460958"!
      final hMaineUs = await HandleRepo.upsertHandle(Handle(address: '+12079460958', service: 'iMessage', country: 'US'));
      final hLondonUk = await HandleRepo.upsertHandle(Handle(address: '+442079460958', service: 'iMessage', country: 'GB'));

      // Short code collision traps & non-phone handles
      final hShortA = await HandleRepo.upsertHandle(Handle(address: '32789', service: 'SMS'));
      final hShortB = await HandleRepo.upsertHandle(Handle(address: '73889', service: 'SMS'));
      final hBiz = await HandleRepo.upsertHandle(
        Handle(address: 'urn:biz:12345678-1234-1234-1234-1234567890ab', service: 'iMessage'),
      );
      final hAlpha = await HandleRepo.upsertHandle(Handle(address: '360Bank', service: 'SMS'));

      adapter.handler = (_) async => _json({
        'status': 200,
        'data': [
          {
            'id': 'srv-alice',
            'displayName': 'Alice Wonderland',
            'firstName': 'Alice',
            'lastName': 'Wonderland',
            'phoneNumbers': [
              {'address': '(415) 555-2671', 'label': 'mobile'},
            ],
            'emails': [
              {'address': '  ALICE@Example.COM ', 'label': 'work'},
            ],
          },
          {
            'id': 'srv-uk',
            'displayName': 'Oliver Twist',
            'firstName': 'Oliver',
            'lastName': 'Twist',
            'phoneNumbers': [
              {'address': '07488 874111', 'label': 'mobile'},
            ],
            'emails': [],
          },
          {
            'id': 'srv-london',
            'displayName': 'London Office',
            'company': 'UK Ltd',
            'phoneNumbers': [
              {'address': '+44 20 7946 0958', 'label': 'work'},
            ],
            'emails': [],
          },
          {
            'id': 'srv-shortcode',
            'displayName': 'Bank Alerts',
            'phoneNumbers': [
              {'address': '32789', 'label': 'other'},
            ],
            'emails': [],
          },
          {
            'id': 'srv-numeric-trap',
            'displayName': 'Trap Contact',
            'phoneNumbers': [
              {'address': '360', 'label': 'other'},
            ],
            'emails': [],
          },
        ],
      });

      final stats = await ContactV2Actions.syncContactsToHandlesWithStats({'isV2Server': false});
      expect(stats['deviceContactCount'], 5);
      expect(stats['matchedContactCount'], 4); // Trap Contact must NOT match 360Bank

      // Alice matched BOTH her US E.164 phone handle and her case-insensitive email handle
      final loadedUs = await HandleRepo.findById(hUsE164.id!, hydrateContacts: true);
      final loadedEmail = await HandleRepo.findById(hEmail.id!, hydrateContacts: true);
      expect(loadedUs!.contacts.map((c) => c.nativeContactId), ['srv-alice']);
      expect(loadedEmail!.contacts.map((c) => c.nativeContactId), ['srv-alice']);

      // Oliver matched UK E.164 handle via UK national 0-trunk format
      final loadedUk = await HandleRepo.findById(hUkE164.id!, hydrateContacts: true);
      expect(loadedUk!.contacts.map((c) => c.nativeContactId), ['srv-uk']);

      // London Office (+442079460958) matched ONLY London UK, NOT Maine US (+12079460958)!
      final loadedLondon = await HandleRepo.findById(hLondonUk.id!, hydrateContacts: true);
      final loadedMaine = await HandleRepo.findById(hMaineUs.id!, hydrateContacts: true);
      expect(loadedLondon!.contacts.map((c) => c.nativeContactId), ['srv-london']);
      expect(loadedMaine!.contacts, isEmpty);

      // Short code 32789 matched ONLY 32789, NOT 73889!
      final loadedShortA = await HandleRepo.findById(hShortA.id!, hydrateContacts: true);
      final loadedShortB = await HandleRepo.findById(hShortB.id!, hydrateContacts: true);
      expect(loadedShortA!.contacts.map((c) => c.nativeContactId), ['srv-shortcode']);
      expect(loadedShortB!.contacts, isEmpty);

      // Business urn:biz and alphanumeric 360Bank handles remain unlinked
      final loadedBiz = await HandleRepo.findById(hBiz.id!, hydrateContacts: true);
      final loadedAlpha = await HandleRepo.findById(hAlpha.id!, hydrateContacts: true);
      expect(loadedBiz!.contacts, isEmpty);
      expect(loadedAlpha!.contacts, isEmpty);
    });

    test('prunes deleted contacts on subsequent sync and updates affected handle IDs', () async {
      final h1 = await HandleRepo.upsertHandle(Handle(address: '+14155550001', service: 'iMessage'));
      final h2 = await HandleRepo.upsertHandle(Handle(address: '+14155550002', service: 'iMessage'));

      // Initial sync with 2 contacts
      adapter.handler = (_) async => _json({
        'status': 200,
        'data': [
          {
            'id': 'c1',
            'displayName': 'One',
            'phoneNumbers': [
              {'address': '+14155550001'},
            ],
            'emails': [],
          },
          {
            'id': 'c2',
            'displayName': 'Two',
            'phoneNumbers': [
              {'address': '+14155550002'},
            ],
            'emails': [],
          },
        ],
      });
      await ContactV2Actions.syncContactsToHandles({'isV2Server': false});
      expect(await ContactRepo.count(), 2);

      // Second sync removes c2 and renames c1 -> c2 is pruned, both h1 and h2 reported affected
      adapter.handler = (_) async => _json({
        'status': 200,
        'data': [
          {
            'id': 'c1',
            'displayName': 'One Renamed',
            'phoneNumbers': [
              {'address': '+14155550001'},
            ],
            'emails': [],
          },
        ],
      });
      final affected = await ContactV2Actions.syncContactsToHandles({'isV2Server': false});
      expect(await ContactRepo.count(), 1);
      expect(affected, containsAll([h1.id, h2.id]));
      expect((await HandleRepo.findById(h2.id!, hydrateContacts: true))!.contacts, isEmpty);
      expect((await HandleRepo.findById(h1.id!, hydrateContacts: true))!.displayName, 'One Renamed');
    });

    test('HandleActions preserves user overrides (color, defaultPhone, defaultEmail) and formats addresses', () async {
      // Save initial handle with user overrides
      final id1 = await HandleActions.saveHandleAsync({
        'handleData': {
          'ROWID': 10,
          'address': '07911 123456',
          'service': 'iMessage',
          'country': 'gb',
          'color': '#AABBCC',
          'defaultPhone': '+447911123456',
          'defaultEmail': 'uk@example.com',
        },
        'updateColor': true,
        'matchOnOriginalROWID': false,
      });

      final saved = await HandleRepo.findById(id1, hydrateContacts: false);
      expect(saved, isNotNull);
      expect(saved!.formattedAddress, '+44 7911 123456');
      expect(saved.color, '#AABBCC');
      expect(saved.defaultPhone, '+447911123456');
      expect(saved.defaultEmail, 'uk@example.com');

      // Re-save with updateColor: false and null defaults -> preserves existing color & defaults
      final id2 = await HandleActions.saveHandleAsync({
        'handleData': {
          'ROWID': 10,
          'address': '07911 123456',
          'service': 'iMessage',
          'country': 'gb',
          'color': '#000000',
        },
        'updateColor': false,
        'matchOnOriginalROWID': true,
      });
      expect(id2, id1);
      final preserved = await HandleRepo.findById(id1, hydrateContacts: false);
      expect(preserved!.color, '#AABBCC');
      expect(preserved.defaultPhone, '+447911123456');
      expect(preserved.defaultEmail, 'uk@example.com');

      // Explicitly clearing color with updateColor: true sets color to null
      await HandleActions.saveHandleAsync({
        'handleData': {
          'ROWID': 10,
          'address': '07911 123456',
          'service': 'iMessage',
          'country': 'gb',
          'color': null,
        },
        'updateColor': true,
        'matchOnOriginalROWID': true,
      });
      expect((await HandleRepo.findById(id1, hydrateContacts: false))!.color, isNull);

      // Bulk save formats short code and E.164 handles without corrupting short codes
      final bulkIds = await HandleActions.bulkSaveHandlesAsync({
        'handlesData': [
          {'ROWID': 20, 'address': '22000', 'service': 'SMS', 'country': 'US'},
          {'ROWID': 21, 'address': '+14155552671', 'service': 'iMessage', 'country': 'US'},
        ],
        'matchOnOriginalROWID': true,
      });
      expect(bulkIds.length, 2);
      expect((await HandleRepo.findByOriginalRowId(20, hydrateContacts: false))!.formattedAddress, '22000');
      expect((await HandleRepo.findByOriginalRowId(21, hydrateContacts: false))!.formattedAddress, '+1 415-555-2671');

      // findOneHandleAsync lookup modes
      expect(await HandleActions.findOneHandleAsync({'originalROWID': 20}), bulkIds[0]);
      expect(await HandleActions.findOneHandleAsync({'address': '+14155552671', 'service': 'iMessage'}), bulkIds[1]);
      expect((await HandleActions.findHandlesAsync(null)).length, 3);
    });

    test('planContactUpload creates, updates, deletes only this deviceId and ignores Mac api contacts', () {
      final server = <Map<String, dynamic>>[
        // Mac's own contact (sourceType: api) — never touched
        {
          'id': 'mac-1',
          'sourceType': 'api',
          'externalId': 'devA:1',
          'displayName': 'Mac Own',
          'phoneNumbers': [],
          'emails': [],
        },
        // Unchanged contact from devA
        {
          'id': 'db-unchanged',
          'sourceType': 'db',
          'externalId': 'devA:10',
          'displayName': 'Same',
          'firstName': 'Same',
          'lastName': null,
          'phoneNumbers': [
            {'address': '+15551112222'},
          ],
          'emails': [],
        },
        // Modified contact from devA
        {
          'id': 'db-modified',
          'sourceType': 'db',
          'externalId': 'devA:11',
          'displayName': 'Old Name',
          'firstName': 'Old',
          'lastName': 'Name',
          'phoneNumbers': [],
          'emails': [],
        },
        // Deleted on devA
        {
          'id': 'db-deleted',
          'sourceType': 'db',
          'externalId': 'devA:12',
          'displayName': 'Gone',
          'phoneNumbers': [],
          'emails': [],
        },
        // Another device's contact — MUST NOT be deleted by devA
        {
          'id': 'db-other-device',
          'sourceType': 'db',
          'externalId': 'devB:99',
          'displayName': 'Other Phone',
          'phoneNumbers': [],
          'emails': [],
        },
      ];

      final local = <Map<String, dynamic>>[
        {
          'externalId': 'devA:10',
          'displayName': 'Same',
          'firstName': 'Same',
          'lastName': null,
          'phoneNumbers': ['+15551112222'],
          'emails': <String>[],
        },
        {
          'externalId': 'devA:11',
          'displayName': 'New Name',
          'firstName': 'New',
          'lastName': 'Name',
          'phoneNumbers': <String>[],
          'emails': <String>[],
        },
        {
          'externalId': 'devA:13',
          'displayName': 'Brand New',
          'firstName': 'Brand',
          'lastName': 'New',
          'phoneNumbers': ['+15559990000'],
          'emails': <String>[],
        },
      ];

      final plan = ContactV2Actions.planContactUpload(server, local, deviceId: 'devA');
      expect(plan.updates.map((c) => c['id']), ['db-modified']);
      expect(plan.creates.map((c) => c['externalId']), ['devA:13']);
      expect(plan.deletes, ['db-deleted']);

      // Safety guard: empty local list deletes nothing
      final emptyPlan = ContactV2Actions.planContactUpload(server, const [], deviceId: 'devA');
      expect(emptyPlan.deletes, isEmpty);
    });
  });
}
