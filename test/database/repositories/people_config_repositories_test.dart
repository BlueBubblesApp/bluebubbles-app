import 'dart:ui';

import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/theme_entity.dart';
import 'package:bluebubbles/database/repositories/mappers/people_config_mappers.dart';
import 'package:bluebubbles/database/repositories/repositories.dart';
import 'package:bluebubbles/helpers/ui/theme_helpers.dart' show BubbleColors, BubbleText;
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late HandleRepository handleRepo;
  late ContactRepository contactRepo;
  late CustomGroupRepository groupRepo;
  late ThemeRepository themeRepo;
  late FcmRepository fcmRepo;

  setUp(() {
    db = AppDatabase.inMemory();
    handleRepo = DriftHandleRepository(db);
    contactRepo = DriftContactRepository(db);
    groupRepo = DriftCustomGroupRepository(db);
    themeRepo = DriftThemeRepository(db);
    fcmRepo = DriftFcmRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> insertChat(String guid) {
    return db.into(db.chatsTable).insert(ChatsTableCompanion.insert(guid: guid));
  }

  group('People & Config Mappers', () {
    test('themeFromRow falls back to defaultLightThemeData on malformed JSON', () {
      const brokenRow = ThemeRow(
        id: 7,
        name: 'Corrupted',
        gradientBg: true,
        googleFont: 'Default',
        themeDataJson: '{not-valid-json',
      );
      final mapped = themeFromRow(brokenRow);
      expect(mapped.id, 7);
      expect(mapped.name, 'Corrupted');
      expect(mapped.gradientBg, isTrue);
      expect(mapped.data.colorScheme.primary, ThemeStruct.defaultLightThemeData.colorScheme.primary);
    });

    test('handleToCompanion respects includeId and defaults empty service', () {
      final h = Handle(id: 42, address: '+15550001111', service: '');
      final withoutId = handleToCompanion(h);
      expect(withoutId.id, const Value<int>.absent());
      expect(withoutId.service.value, 'iMessage');
      expect(withoutId.uniqueAddressAndService.value, '+15550001111/iMessage');

      final withId = handleToCompanion(h, includeId: true);
      expect(withId.id, const Value(42));
    });
  });

  group('HandleRepository', () {
    test('upserts handles, resolves uniqueAddressAndService conflicts, and preserves metadata', () async {
      final inserted = await handleRepo.upsertHandle(
        Handle(
          originalROWID: 101,
          address: '+15551234567',
          formattedAddress: '+1 (555) 123-4567',
          service: 'iMessage',
          country: 'US',
          color: '#3366FF',
        ),
      );
      expect(inserted.id, isNotNull);
      expect(inserted.originalROWID, 101);
      expect(inserted.color, '#3366FF');

      // Conflict on uniqueAddressAndService with null metadata preserves existing values & PK
      final merged = await handleRepo.upsertHandle(
        Handle(address: '+15551234567', service: 'iMessage', defaultEmail: 'alice@example.com'),
      );
      expect(merged.id, inserted.id);
      expect(merged.originalROWID, 101);
      expect(merged.color, '#3366FF');
      expect(merged.formattedAddress, '+1 (555) 123-4567');
      expect(merged.defaultEmail, 'alice@example.com');
      expect(await handleRepo.count(), 1);

      // Non-null incoming metadata updates existing fields
      final updated = await handleRepo.upsertHandle(
        Handle(originalROWID: 202, address: '+15551234567', service: 'iMessage', color: '#00AA55'),
      );
      expect(updated.id, inserted.id);
      expect(updated.originalROWID, 202);
      expect(updated.color, '#00AA55');
    });

    test('bulkUpsertHandles inserts and updates in one transaction', () async {
      final firstBatch = await handleRepo.bulkUpsertHandles([
        Handle(originalROWID: 1, address: '+15550000001', service: 'iMessage'),
        Handle(originalROWID: 2, address: '+15550000001', service: 'SMS'),
        Handle(address: 'bob@example.com', service: 'iMessage'),
      ]);
      expect(firstBatch, hasLength(3));
      expect(await handleRepo.count(), 3);

      // Conflict on existing + one new
      final secondBatch = await handleRepo.bulkUpsertHandles([
        Handle(originalROWID: 3, address: 'bob@example.com', service: 'iMessage', country: 'CA'),
        Handle(address: 'orphan@example.com', service: 'iMessage'),
      ]);
      expect(secondBatch, hasLength(2));
      expect(secondBatch[0].id, firstBatch[2].id);
      expect(secondBatch[0].originalROWID, 3);
      expect(secondBatch[0].country, 'CA');
      expect(await handleRepo.count(), 4);
    });

    test('supports lookups by id, ids, address, addresses, uniqueKey, originalRowId, and missing rowid', () async {
      final saved = await handleRepo.bulkUpsertHandles([
        Handle(originalROWID: 10, address: '+15551112222', service: 'iMessage'),
        Handle(originalROWID: 11, address: '+15551112222', service: 'SMS'),
        Handle(address: 'missing@example.com', service: 'iMessage'),
      ]);

      final byId = await handleRepo.findById(saved[0].id!, hydrateContacts: false);
      expect(byId?.uniqueAddressAndService, '+15551112222/iMessage');

      final many = await handleRepo.findManyByIds([saved[0].id!, saved[2].id!, 99999], hydrateContacts: false);
      expect(many.map((h) => h.id).toList(), [saved[0].id, saved[2].id]);

      final byAddr = await handleRepo.findByAddress('+15551112222', hydrateContacts: false);
      expect(byAddr?.id, saved[0].id);

      final byAddrs = await handleRepo.findByAddresses(['+15551112222', 'missing@example.com'], hydrateContacts: false);
      expect(byAddrs, hasLength(3));

      final byUnique = await handleRepo.findByUniqueKey('+15551112222/SMS', hydrateContacts: false);
      expect(byUnique?.id, saved[1].id);

      final manyByUnique = await handleRepo.findManyByUniqueKeys(
        ['+15551112222/SMS', 'missing@example.com/iMessage', 'nonexistent/iMessage', '+15551112222/SMS'],
        hydrateContacts: false,
      );
      expect(manyByUnique.map((h) => h.id).toList(), [saved[1].id, saved[2].id]);
      expect(await handleRepo.findManyByUniqueKeys(const [], hydrateContacts: false), isEmpty);

      final byOrig = await handleRepo.findByOriginalRowId(11, hydrateContacts: false);
      expect(byOrig?.id, saved[1].id);

      final manyByOrig = await handleRepo.findManyByOriginalRowIds([11, 10, 99999, 10], hydrateContacts: false);
      expect(manyByOrig.map((h) => h.id).toList(), [saved[0].id, saved[1].id]);
      expect(await handleRepo.findManyByOriginalRowIds(const [], hydrateContacts: false), isEmpty);

      final missingOrig = await handleRepo.findMissingOriginalRowId();
      expect(missingOrig.map((h) => h.address).toList(), ['missing@example.com']);
    });

    test('updateColor and updateDefaults modify targeted columns cleanly', () async {
      final h = await handleRepo.upsertHandle(Handle(address: '+15559998888'));
      final id = h.id!;

      await handleRepo.updateColor(id, '#FF00AA');
      expect((await handleRepo.findById(id, hydrateContacts: false))?.color, '#FF00AA');

      await handleRepo.updateColor(id, null);
      expect((await handleRepo.findById(id, hydrateContacts: false))?.color, isNull);

      await handleRepo.updateDefaults(id, defaultEmail: 'first@example.com');
      var fetched = await handleRepo.findById(id, hydrateContacts: false);
      expect(fetched?.defaultEmail, 'first@example.com');
      expect(fetched?.defaultPhone, isNull);

      // Updating defaultPhone must not clobber defaultEmail
      await handleRepo.updateDefaults(id, defaultPhone: '+15559998888');
      fetched = await handleRepo.findById(id, hydrateContacts: false);
      expect(fetched?.defaultEmail, 'first@example.com');
      expect(fetched?.defaultPhone, '+15559998888');
    });

    test('hydrates N:M contacts in batch with native contacts prioritized and handles delete cascades', () async {
      final handles = await handleRepo.bulkUpsertHandles([
        Handle(address: '+15551000001', service: 'iMessage'),
        Handle(address: 'alice@example.com', service: 'iMessage'),
        Handle(address: 'unlinked@example.com', service: 'iMessage'),
      ]);

      final serverContact = await contactRepo.upsertContact(
        ContactV2(
          nativeContactId: 'server-alice',
          displayName: 'Alice (Server)',
          isNative: false,
          addresses: ['+15551000001'],
        ),
      );
      final nativeContact = await contactRepo.upsertContact(
        ContactV2(
          nativeContactId: 'native-alice',
          displayName: 'Alice Native',
          nickname: 'Ali',
          isNative: true,
          addresses: ['+15551000001', 'alice@example.com'],
        ),
      );

      await contactRepo.bulkReplaceContactHandleLinks({
        serverContact.id: [handles[0].id!],
        nativeContact.id: [handles[0].id!, handles[1].id!],
      });

      final allHydrated = await handleRepo.getAll(hydrateContacts: true);
      expect(allHydrated, hasLength(3));
      // Handle 0 has both contacts, native first
      expect(allHydrated[0].contacts.map((c) => c.nativeContactId).toList(), ['native-alice', 'server-alice']);
      expect(allHydrated[0].displayName, 'Ali');
      // Handle 1 has native contact
      expect(allHydrated[1].contacts.map((c) => c.nativeContactId).toList(), ['native-alice']);
      // Handle 2 has no contacts
      expect(allHydrated[2].contacts, isEmpty);

      // Deleting handle 0 removes only its join rows and leaves contacts intact
      expect(await handleRepo.deleteById(handles[0].id!), 1);
      expect(await handleRepo.count(), 2);
      final remainingLinks = await contactRepo.findById(nativeContact.id, hydrateHandles: true);
      expect(remainingLinks?.handleIds, [handles[1].id!]);
      expect(remainingLinks?.handles.map((h) => h.address).toList(), ['alice@example.com']);

      await handleRepo.deleteAll();
      expect(await handleRepo.count(), 0);
    });
  });

  group('ContactRepository', () {
    test('upserts contacts with JSON fields and resolves nativeContactId conflicts without breaking links', () async {
      final h = await handleRepo.upsertHandle(Handle(address: '+15552223333'));
      final created = await contactRepo.upsertContact(
        ContactV2(
          nativeContactId: 'cid-1',
          displayName: 'Jane Doe',
          isNative: true,
          avatarPath: '/avatars/jane.jpg',
          addresses: ['+15552223333', 'jane@example.com'],
          nickname: 'Janie',
          firstName: 'Jane',
          lastName: 'Doe',
          middleName: 'M',
          namePrefix: 'Dr.',
          nameSuffix: 'Jr.',
          company: 'Acme Corp',
          phoneNumbers: const [ContactPhone(number: '+1 555-222-3333', label: 'mobile')],
          emailAddresses: const [ContactEmail(address: 'jane@example.com', label: 'work')],
        ),
      );
      expect(created.id, greaterThan(0));
      await contactRepo.replaceHandleLinks(created.id, [h.id!]);

      // Upsert with same nativeContactId updates fields while keeping id & handle links
      final updated = await contactRepo.upsertContact(
        ContactV2(
          nativeContactId: 'cid-1',
          displayName: 'Jane Smith',
          isNative: true,
          addresses: ['+15552223333', 'jane.smith@example.com'],
          firstName: 'Jane',
          lastName: 'Smith',
          phoneNumbers: const [
            ContactPhone(number: '+1 555-222-3333', label: 'mobile'),
            ContactPhone(number: '+1 555-444-5555', label: 'work'),
          ],
          emailAddresses: const [ContactEmail(address: 'jane.smith@example.com', label: 'personal')],
        ),
      );
      expect(updated.id, created.id);
      expect(await contactRepo.count(), 1);

      final fetched = await contactRepo.findByNativeId('cid-1', hydrateHandles: true);
      expect(fetched, isNotNull);
      expect(fetched!.displayName, 'Jane Smith');
      expect(fetched.lastName, 'Smith');
      expect(fetched.nickname, isNull);
      expect(fetched.phoneNumbers, hasLength(2));
      expect(fetched.phoneNumbers[1], const ContactPhone(number: '+1 555-444-5555', label: 'work'));
      expect(fetched.emailAddresses, const [ContactEmail(address: 'jane.smith@example.com', label: 'personal')]);
      expect(fetched.handleIds, [h.id!]);
      expect(fetched.handles.single.address, '+15552223333');
    });

    test('findByAddress matches normalized emails, formatted phone numbers, and prefers native contacts', () async {
      await contactRepo.bulkUpsertContacts([
        ContactV2(
          nativeContactId: 'srv-1',
          displayName: 'Server Bob',
          isNative: false,
          addresses: ['+15557778888', 'bob@example.com'],
        ),
        ContactV2(
          nativeContactId: 'nat-1',
          displayName: 'Native Bob',
          isNative: true,
          addresses: ['+1 (555) 777-8888', 'BOB@Example.COM'],
        ),
        ContactV2(
          nativeContactId: 'nat-2',
          displayName: 'Formatted Only',
          isNative: true,
          addresses: ['(555) 333-4444'],
        ),
      ]);

      final byPhone = await contactRepo.findByAddress('+15557778888');
      expect(byPhone?.nativeContactId, 'nat-1');

      final byEmail = await contactRepo.findByAddress('Bob@Example.com');
      expect(byEmail?.nativeContactId, 'nat-1');

      // Fallback scan catches phone stored with parentheses/spaces
      final byFormatted = await contactRepo.findByAddress('5553334444');
      expect(byFormatted?.nativeContactId, 'nat-2');

      expect(await contactRepo.findByAddress('nobody@example.com'), isNull);
    });

    test('getAll ordering, getContactsForHandleIds, link replacement, and delete methods', () async {
      final handles = await handleRepo.bulkUpsertHandles([
        Handle(address: '+15550000010'),
        Handle(address: '+15550000020'),
      ]);

      final contacts = await contactRepo.bulkUpsertContacts([
        ContactV2(nativeContactId: 'c-z', displayName: 'Zoe', isNative: false),
        ContactV2(nativeContactId: 'c-a', displayName: 'Aaron', isNative: true),
        ContactV2(nativeContactId: 'c-m', displayName: 'Maya', isNative: false),
      ]);

      final allSorted = await contactRepo.getAll();
      expect(allSorted.map((c) => c.displayName).toList(), ['Aaron', 'Maya', 'Zoe']);

      await contactRepo.replaceHandleLinks(contacts[1].id, [handles[0].id!, handles[1].id!, handles[0].id!]);
      await contactRepo.replaceHandleLinks(contacts[0].id, [handles[0].id!]);

      final byHandle = await contactRepo.getContactsForHandleIds([handles[0].id!, handles[1].id!, 999]);
      expect(byHandle[handles[0].id!]!.map((c) => c.nativeContactId).toList(), ['c-a', 'c-z']);
      expect(byHandle[handles[1].id!]!.map((c) => c.nativeContactId).toList(), ['c-a']);
      expect(byHandle.containsKey(999), isFalse);

      // Replace handle links with empty list clears links
      await contactRepo.replaceHandleLinks(contacts[0].id, []);
      final afterClear = await contactRepo.getContactsForHandleIds([handles[0].id!]);
      expect(afterClear[handles[0].id!]!.map((c) => c.nativeContactId).toList(), ['c-a']);

      // deleteNonNative removes server contacts only
      expect(await contactRepo.deleteNonNative(), 2);
      expect((await contactRepo.getAll()).map((c) => c.nativeContactId).toList(), ['c-a']);

      // Re-add and test deleteByIds / deleteByNativeIds / deleteAll
      final extra = await contactRepo.bulkUpsertContacts([
        ContactV2(nativeContactId: 'c-1', displayName: 'One', isNative: true),
        ContactV2(nativeContactId: 'c-2', displayName: 'Two', isNative: true),
        ContactV2(nativeContactId: 'c-3', displayName: 'Three', isNative: true),
      ]);
      expect(await contactRepo.deleteByIds([extra[0].id]), 1);
      expect(await contactRepo.deleteByNativeIds(['c-2']), 1);
      expect(await contactRepo.count(), 2);

      expect(await contactRepo.deleteAll(), 2);
      expect(await contactRepo.count(), 0);
    });
  });

  group('CustomGroupRepository', () {
    test('upserts groups with chat links, hydrates in batch, supports chat mutations, reorder, and delete', () async {
      final chat1 = await insertChat('iMessage;-;+15550000001');
      final chat2 = await insertChat('iMessage;-;+15550000002');
      final chat3 = await insertChat('iMessage;-;+15550000003');

      final work = await groupRepo.upsertGroup(
        CustomGroup(name: 'Work', sortOrder: 2, showUnreadBadge: true, chatIds: [chat1, chat2, chat1]),
      );
      final family = await groupRepo.upsertGroup(
        CustomGroup(name: 'Family', sortOrder: 0, showUnreadBadge: false, chatIds: [chat2, chat3]),
      );
      final vip = await groupRepo.upsertGroup(CustomGroup(name: 'VIP', sortOrder: 1));

      expect(work.id, isNotNull);
      expect(work.chatIds, [chat1, chat2]);

      // getAll ordered by sortOrder ASC, id ASC with batch-hydrated chatIds
      var all = await groupRepo.getAll();
      expect(all.map((g) => g.name).toList(), ['Family', 'VIP', 'Work']);
      expect(all[0].chatIds, [chat2, chat3]);
      expect(all[1].chatIds, isEmpty);
      expect(all[2].chatIds, [chat1, chat2]);

      // findById & findByName
      expect((await groupRepo.findById(family.id!))?.showUnreadBadge, isFalse);
      expect((await groupRepo.findByName('Work'))?.chatIds, [chat1, chat2]);

      // Upsert by unique name without chatIds preserves existing chat links
      final updatedWork = await groupRepo.upsertGroup(CustomGroup(name: 'Work', sortOrder: 2, showUnreadBadge: false));
      expect(updatedWork.id, work.id);
      expect(updatedWork.showUnreadBadge, isFalse);
      expect(updatedWork.chatIds, [chat1, chat2]);

      // Rename by ID
      final renamed = await groupRepo.upsertGroup(updatedWork.copyWith(name: 'Office'));
      expect(renamed.id, work.id);
      expect(renamed.name, 'Office');
      expect(await groupRepo.findByName('Work'), isNull);

      // addChat (idempotent), removeChat, setChats
      await groupRepo.addChat(vip.id!, chat1);
      await groupRepo.addChat(vip.id!, chat1);
      await groupRepo.addChat(vip.id!, chat3);
      expect((await groupRepo.findById(vip.id!))?.chatIds, [chat1, chat3]);

      await groupRepo.removeChat(vip.id!, chat1);
      expect((await groupRepo.findById(vip.id!))?.chatIds, [chat3]);

      await groupRepo.setChats(vip.id!, [chat2, chat3]);
      expect((await groupRepo.findById(vip.id!))?.chatIds, [chat2, chat3]);

      // reorder
      await groupRepo.reorder([work.id!, vip.id!, family.id!]);
      all = await groupRepo.getAll();
      expect(all.map((g) => g.name).toList(), ['Office', 'VIP', 'Family']);
      expect(all.map((g) => g.sortOrder).toList(), [0, 1, 2]);

      // deleteById cascades join rows but preserves chats
      expect(await groupRepo.deleteById(vip.id!), 1);
      expect(await groupRepo.findById(vip.id!), isNull);
      final remainingLinks = await (db.select(db.customGroupChatsTable)..where((t) => t.groupId.equals(vip.id!))).get();
      expect(remainingLinks, isEmpty);
      expect(await db.select(db.chatsTable).get(), hasLength(3));
    });
  });

  group('ThemeRepository', () {
    test('persists full ThemeData JSON, handles name conflict upserts, bulk upsert, and deletion', () async {
      expect(await themeRepo.isEmpty(), isTrue);

      final customData = ThemeStruct.defaultLightThemeData.copyWith(
        colorScheme: ThemeStruct.defaultLightThemeData.colorScheme.copyWith(
          primary: const Color(0xFFAA11BB),
          secondary: const Color(0xFF11CCDD),
        ),
        extensions: [
          const BubbleColors(
            iMessageBubbleColor: Color(0xFF123456),
            oniMessageBubbleColor: Color(0xFFFFFFFF),
            smsBubbleColor: Color(0xFF22AA33),
            onSmsBubbleColor: Color(0xFF000000),
            receivedBubbleColor: Color(0xFFEEEEEE),
            onReceivedBubbleColor: Color(0xFF111111),
          ),
          BubbleText(bubbleText: ThemeStruct.defaultLightThemeData.textTheme.bodyMedium!.copyWith(fontSize: 18)),
        ],
      );

      final saved = await themeRepo.upsertTheme(
        ThemeStruct(name: 'Custom Neon', gradientBg: true, googleFont: 'Default', themeData: customData),
      );
      expect(saved.id, isNotNull);
      expect(await themeRepo.isEmpty(), isFalse);

      final loaded = await themeRepo.findByName('Custom Neon');
      expect(loaded, isNotNull);
      expect(loaded!.id, saved.id);
      expect(loaded.gradientBg, isTrue);
      expect(loaded.googleFont, 'Default');
      expect(loaded.data.colorScheme.primary.toARGB32(), const Color(0xFFAA11BB).toARGB32());
      expect(loaded.data.colorScheme.secondary.toARGB32(), const Color(0xFF11CCDD).toARGB32());
      final loadedBubbles = loaded.data.extensions[BubbleColors] as BubbleColors?;
      expect(loadedBubbles?.iMessageBubbleColor?.toARGB32(), const Color(0xFF123456).toARGB32());
      final loadedBubbleText = loaded.data.extensions[BubbleText] as BubbleText?;
      expect(loadedBubbleText?.bubbleText.fontSize, 18);

      // Upsert conflict on name preserves ID and updates properties
      final updated = await themeRepo.upsertTheme(
        ThemeStruct(
          name: 'Custom Neon',
          gradientBg: false,
          googleFont: 'Default',
          themeData: ThemeStruct.defaultLightThemeData,
        ),
      );
      expect(updated.id, saved.id);
      expect(updated.gradientBg, isFalse);
      expect(await themeRepo.getAll(), hasLength(1));

      // Bulk upsert
      final bulk = await themeRepo.bulkUpsertThemes([
        ThemeStruct(name: 'OLED Dark', gradientBg: false),
        ThemeStruct(name: 'Bright White', gradientBg: false),
        ThemeStruct(name: 'Custom Neon', gradientBg: true),
      ]);
      expect(bulk, hasLength(3));
      expect(bulk[2].id, saved.id);
      expect((await themeRepo.getAll()).map((t) => t.name).toList(), ['Custom Neon', 'OLED Dark', 'Bright White']);

      expect(await themeRepo.deleteByName('OLED Dark'), 1);
      expect(await themeRepo.findByName('OLED Dark'), isNull);
      expect(await themeRepo.getAll(), hasLength(2));

      expect(await themeRepo.deleteAll(), 2);
      expect(await themeRepo.isEmpty(), isTrue);
    });
  });

  group('FcmRepository', () {
    test('maintains a single row across saves, prunes stale duplicates, and clears cleanly', () async {
      expect(await fcmRepo.getFcmData(), isNull);

      final first = await fcmRepo.saveFcmData(
        FCMData(
          projectID: 'proj-alpha',
          storageBucket: 'proj-alpha.appspot.com',
          apiKey: 'key-1',
          firebaseURL: 'https://proj-alpha.firebaseio.com',
          clientID: '12345',
          applicationID: '1:12345:android:abc',
        ),
      );
      expect(first.id, isNotNull);
      expect((await fcmRepo.getFcmData())?.projectID, 'proj-alpha');

      // Second save updates existing singleton row in place
      final second = await fcmRepo.saveFcmData(
        FCMData(
          projectID: 'proj-beta',
          storageBucket: 'proj-beta.appspot.com',
          apiKey: 'key-2',
          firebaseURL: 'https://proj-beta.firebaseio.com',
          clientID: '67890',
          applicationID: '1:67890:android:xyz',
        ),
      );
      expect(second.id, first.id);
      expect(await db.select(db.fcmDataTable).get(), hasLength(1));
      final loaded = await fcmRepo.getFcmData();
      expect(loaded, second);

      // Simulate accidental duplicate row in DB; saveFcmData must collapse back to 1 row
      await db.into(db.fcmDataTable).insert(const FcmDataTableCompanion(projectId: Value('stale-dup')));
      expect(await db.select(db.fcmDataTable).get(), hasLength(2));

      final consolidated = await fcmRepo.saveFcmData(FCMData(projectID: 'proj-gamma', apiKey: 'key-3'));
      expect(consolidated.id, first.id);
      expect(await db.select(db.fcmDataTable).get(), hasLength(1));
      expect((await fcmRepo.getFcmData())?.projectID, 'proj-gamma');
      expect((await fcmRepo.getFcmData())?.storageBucket, isNull);

      expect(await fcmRepo.clearFcmData(), 1);
      expect(await fcmRepo.getFcmData(), isNull);
    });
  });
}
