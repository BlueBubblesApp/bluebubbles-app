import 'package:bluebubbles/database/entities/entities.dart';
import 'package:bluebubbles/database/global/attributed_body.dart';
import 'package:bluebubbles/database/global/message_summary_info.dart';
import 'package:bluebubbles/database/global/payload_data.dart';
import 'package:bluebubbles/helpers/types/constants.dart' show MessageStatusIndicator, PayloadType;
import 'package:bluebubbles/helpers/ui/theme_helpers.dart' show BubbleColors, BubbleText;
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ThemeData _buildDarkThemeData() {
  final base = FlexColorScheme(
    textTheme: Typography.englishLike2021.merge(Typography.whiteMountainView),
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.deepPurple,
      surface: Colors.black,
      surfaceContainerHighest: const Color(0xFF323332),
      error: Colors.red,
      brightness: Brightness.dark,
    ),
    useMaterial3: true,
  ).toTheme;
  return base.copyWith(
    splashFactory: InkSparkle.splashFactory,
    extensions: [
      const BubbleColors(
        iMessageBubbleColor: Color(0xFF1982FC),
        oniMessageBubbleColor: Colors.white,
        smsBubbleColor: Color(0xFF43CC47),
        onSmsBubbleColor: Colors.white,
        receivedBubbleColor: Color(0xFF323332),
        onReceivedBubbleColor: Colors.white,
      ),
      BubbleText(
        bubbleText: Typography.englishLike2021.bodyMedium!.copyWith(
          fontSize: 17,
          height: Typography.englishLike2021.bodyMedium!.height! * 0.85,
          color: Colors.white,
        ),
      ),
    ],
  );
}

void main() {
  group('FCMData', () {
    test('defaults to all null fields and isNull == true', () {
      final fcm = FCMData();
      expect(fcm.id, isNull);
      expect(fcm.projectID, isNull);
      expect(fcm.storageBucket, isNull);
      expect(fcm.apiKey, isNull);
      expect(fcm.firebaseURL, isNull);
      expect(fcm.clientID, isNull);
      expect(fcm.applicationID, isNull);
      expect(fcm.isNull, isTrue);
    });

    test('isNull requires all fields except firebaseURL', () {
      final completeWithoutUrl = FCMData(
        projectID: 'proj-1',
        storageBucket: 'proj-1.appspot.com',
        apiKey: 'api-key-123',
        clientID: '1234567890',
        applicationID: '1:123:android:abc',
      );
      expect(completeWithoutUrl.isNull, isFalse);

      expect(FCMData(storageBucket: 'b', apiKey: 'k', clientID: 'c', applicationID: 'a').isNull, isTrue);
      expect(FCMData(projectID: 'p', apiKey: 'k', clientID: 'c', applicationID: 'a').isNull, isTrue);
      expect(FCMData(projectID: 'p', storageBucket: 'b', clientID: 'c', applicationID: 'a').isNull, isTrue);
      expect(FCMData(projectID: 'p', storageBucket: 'b', apiKey: 'k', applicationID: 'a').isNull, isTrue);
      expect(FCMData(projectID: 'p', storageBucket: 'b', apiKey: 'k', clientID: 'c').isNull, isTrue);
    });

    test('fromMap parses nested google-services.json payload and strips client_id suffix', () {
      final payload = {
        'project_info': {
          'project_id': 'my-bb-project',
          'storage_bucket': 'my-bb-project.appspot.com',
          'firebase_url': 'https://my-bb-project.firebaseio.com',
        },
        'client': [
          {
            'client_info': {'mobilesdk_app_id': '1:999:android:deadbeef'},
            'oauth_client': [
              {'client_id': '999888777-abcdefg.apps.googleusercontent.com'},
            ],
            'api_key': [
              {'current_key': 'AIzaSyTestKey'},
            ],
          },
        ],
      };

      final fcm = FCMData.fromMap(payload);
      expect(fcm.projectID, 'my-bb-project');
      expect(fcm.storageBucket, 'my-bb-project.appspot.com');
      expect(fcm.firebaseURL, 'https://my-bb-project.firebaseio.com');
      expect(fcm.apiKey, 'AIzaSyTestKey');
      expect(fcm.clientID, '999888777');
      expect(fcm.applicationID, '1:999:android:deadbeef');
      expect(fcm.isNull, isFalse);
    });

    test('fromMap preserves client_id when it has no hyphen', () {
      final payload = {
        'project_info': {'project_id': 'p', 'storage_bucket': 'b', 'firebase_url': null},
        'client': [
          {
            'client_info': {'mobilesdk_app_id': 'app-1'},
            'oauth_client': [
              {'client_id': 'plainclientid'},
            ],
            'api_key': [
              {'current_key': 'key-1'},
            ],
          },
        ],
      };

      final fcm = FCMData.fromMap(payload);
      expect(fcm.clientID, 'plainclientid');
    });

    test('toMap / fromMap flat round-trip preserves all serialized fields', () {
      final original = FCMData(
        projectID: 'proj-42',
        storageBucket: 'proj-42.appspot.com',
        apiKey: 'secret-key',
        firebaseURL: 'https://proj-42.firebaseio.com',
        clientID: '420000',
        applicationID: '1:42:android:1234',
      );

      final map = original.toMap();
      expect(map, {
        'project_id': 'proj-42',
        'storage_bucket': 'proj-42.appspot.com',
        'api_key': 'secret-key',
        'firebase_url': 'https://proj-42.firebaseio.com',
        'client_id': '420000',
        'application_id': '1:42:android:1234',
      });

      final decoded = FCMData.fromMap(map);
      expect(decoded, equals(original));
      expect(decoded.hashCode, equals(original.hashCode));
    });

    test('copyWith updates specified fields without mutating original', () {
      final original = FCMData(
        id: 1,
        projectID: 'proj-1',
        storageBucket: 'bucket-1',
        apiKey: 'key-1',
        firebaseURL: 'https://one.firebaseio.com',
        clientID: 'client-1',
        applicationID: 'app-1',
      );

      final updated = original.copyWith(id: 2, apiKey: 'key-2', firebaseURL: 'https://two.firebaseio.com');

      expect(updated.id, 2);
      expect(updated.projectID, 'proj-1');
      expect(updated.storageBucket, 'bucket-1');
      expect(updated.apiKey, 'key-2');
      expect(updated.firebaseURL, 'https://two.firebaseio.com');
      expect(updated.clientID, 'client-1');
      expect(updated.applicationID, 'app-1');
      expect(original.id, 1);
      expect(original.apiKey, 'key-1');
    });
  });

  group('ThemeStruct', () {
    test('constructor sets defaults and normalizes empty googleFont', () {
      final t = ThemeStruct(name: 'Bright White');
      expect(t.id, isNull);
      expect(t.name, 'Bright White');
      expect(t.gradientBg, isFalse);
      expect(t.googleFont, 'Default');
      expect(t.data.colorScheme.brightness, Brightness.light);
      expect(t.data.extensions[BubbleColors], isA<BubbleColors>());
      expect(t.data.extensions[BubbleText], isA<BubbleText>());

      final emptyFont = ThemeStruct(name: 'Empty Font', googleFont: '');
      expect(emptyFont.googleFont, 'Default');

      final nullFont = ThemeStruct(name: 'Null Font', googleFont: null);
      expect(nullFont.googleFont, isNull);
    });

    test('toMap / fromMap round-trip preserves light theme fields, colors, and text sizes', () {
      final original = ThemeStruct(id: 7, name: 'Custom Light', gradientBg: true, googleFont: 'Default');

      final map = original.toMap();
      expect(map['ROWID'], 7);
      expect(map['name'], 'Custom Light');
      expect(map['gradientBg'], 1);

      final restored = ThemeStruct.fromMap(map);
      expect(restored.id, 7);
      expect(restored.name, 'Custom Light');
      expect(restored.gradientBg, isTrue);
      expect(restored.googleFont, 'Default');
      expect(restored.data.colorScheme.brightness, Brightness.light);
      expect(restored.data.colorScheme.primary.toARGB32(), original.data.colorScheme.primary.toARGB32());
      expect(restored.data.colorScheme.surface.toARGB32(), original.data.colorScheme.surface.toARGB32());
      expect(
        restored.data.colorScheme.surfaceContainerHighest.toARGB32(),
        original.data.colorScheme.surfaceContainerHighest.toARGB32(),
      );
      expect(restored.textSizes, equals(original.textSizes));

      final origBubbles = original.data.extensions[BubbleColors] as BubbleColors;
      final restoredBubbles = restored.data.extensions[BubbleColors] as BubbleColors;
      expect(restoredBubbles.iMessageBubbleColor?.toARGB32(), origBubbles.iMessageBubbleColor?.toARGB32());
      expect(restoredBubbles.smsBubbleColor?.toARGB32(), origBubbles.smsBubbleColor?.toARGB32());
      expect(restoredBubbles.receivedBubbleColor?.toARGB32(), origBubbles.receivedBubbleColor?.toARGB32());
    });

    test('toMap / fromMap round-trip preserves dark theme and custom bubble text size', () {
      final dark = ThemeStruct(id: 12, name: 'OLED Dark', gradientBg: false, themeData: _buildDarkThemeData());

      final restored = ThemeStruct.fromMap(dark.toMap());
      expect(restored.id, 12);
      expect(restored.name, 'OLED Dark');
      expect(restored.gradientBg, isFalse);
      expect(restored.data.colorScheme.brightness, Brightness.dark);
      expect(restored.data.colorScheme.surface.toARGB32(), Colors.black.toARGB32());
      expect(restored.data.colorScheme.surfaceContainerHighest.toARGB32(), const Color(0xFF323332).toARGB32());
      expect((restored.data.extensions[BubbleText] as BubbleText).bubbleText.fontSize, 17);
    });

    test('dbThemeData and themeDataToJson / themeDataFromJson round-trip JSON strings', () {
      final source = ThemeStruct(name: 'Dark Source', themeData: _buildDarkThemeData());

      final jsonStr = source.dbThemeData;
      expect(jsonStr, equals(ThemeStruct.themeDataToJson(source.data, googleFont: source.googleFont)));

      final decodedData = ThemeStruct.themeDataFromJson(jsonStr);
      expect(decodedData.colorScheme.brightness, Brightness.dark);
      expect(decodedData.colorScheme.primary.toARGB32(), source.data.colorScheme.primary.toARGB32());
      expect(decodedData.colorScheme.surface.toARGB32(), source.data.colorScheme.surface.toARGB32());
      expect((decodedData.extensions[BubbleText] as BubbleText).bubbleText.fontSize, 17);

      final target = ThemeStruct(name: 'Target');
      expect(target.data.colorScheme.brightness, Brightness.light);
      target.dbThemeData = jsonStr;
      expect(target.data.colorScheme.brightness, Brightness.dark);
      expect(target.data.colorScheme.primary.toARGB32(), source.data.colorScheme.primary.toARGB32());
    });

    test('fromMap handles id fallback, boolean gradientBg, and background compat key', () {
      final map = ThemeStruct(name: 'Compat').toMap();
      map.remove('ROWID');
      map['id'] = 99;
      map['gradientBg'] = true;
      final colorScheme = Map<String, dynamic>.from((map['data'] as Map)['colorScheme'] as Map);
      colorScheme.remove('surface');
      colorScheme.remove('onSurface');
      (map['data'] as Map)['colorScheme'] = colorScheme;

      final restored = ThemeStruct.fromMap(map);
      expect(restored.id, 99);
      expect(restored.gradientBg, isTrue);
      expect(restored.data.colorScheme.surface.toARGB32(), colorScheme['background']);
      expect(restored.data.colorScheme.onSurface.toARGB32(), colorScheme['onBackground']);
    });

    test('copyWith updates specified fields without mutating original', () {
      final darkData = _buildDarkThemeData();
      final original = ThemeStruct(id: 3, name: 'Light', gradientBg: false, googleFont: 'Default');

      final updated = original.copyWith(
        id: 4,
        name: 'Dark',
        gradientBg: true,
        googleFont: 'CustomFont',
        data: darkData,
      );

      expect(updated.id, 4);
      expect(updated.name, 'Dark');
      expect(updated.gradientBg, isTrue);
      expect(updated.googleFont, 'CustomFont');
      expect(updated.data.colorScheme.brightness, Brightness.dark);

      expect(original.id, 3);
      expect(original.name, 'Light');
      expect(original.gradientBg, isFalse);
      expect(original.googleFont, 'Default');
      expect(original.data.colorScheme.brightness, Brightness.light);
    });

    test('equality and hashCode are based on name', () {
      final a = ThemeStruct(id: 1, name: 'SameName', gradientBg: false);
      final b = ThemeStruct(id: 2, name: 'SameName', gradientBg: true);
      final c = ThemeStruct(id: 1, name: 'OtherName', gradientBg: false);

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });

    test('exposes colorDescriptions and defaultTextSizes', () {
      expect(ThemeStruct.defaultTextSizes['bubbleText'], 15);
      expect(ThemeStruct.colorDescriptions.containsKey('primary'), isTrue);
      expect(ThemeStruct.colorDescriptions.containsKey('smsBubble'), isTrue);
    });
  });

  group('Chat', () {
    test('toMap / fromMap round-trip preserves all serialized fields and handles', () {
      final latestDate = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final deletedDate = DateTime.fromMillisecondsSinceEpoch(1700005000000);
      final original = Chat(
        id: 10,
        guid: 'iMessage;+;chat12345',
        chatIdentifier: 'chat12345',
        isArchived: true,
        muteType: 'mute_individuals',
        muteArgs: 'until=1700099999',
        isPinned: true,
        hasUnreadMessage: true,
        displayName: 'Project Crew',
        customAvatarPath: '/avatars/crew.png',
        customBackgroundPath: '/bg/crew.jpg',
        pinIndex: 2,
        latestMessageId: 404,
        latestMessageDate: latestDate,
        handles: [
          Handle(id: 1, originalROWID: 11, address: '+15551112222', service: 'iMessage'),
          Handle(id: 2, originalROWID: 12, address: 'bob@example.com', service: 'iMessage'),
        ],
        customGroupIds: [3, 7],
        autoSendReadReceipts: true,
        autoSendTypingIndicators: false,
        textFieldText: 'Draft text',
        textFieldRuns: '[{"start":0,"end":5}]',
        textFieldAttachments: ['/tmp/a.png', '/tmp/b.jpg'],
        dateDeleted: deletedDate,
        style: 43,
        lockChatName: true,
        lockChatIcon: true,
        lastReadMessageGuid: 'msg-last-read',
        customThemeLight: 'LightTheme',
        customThemeDark: 'DarkTheme',
        wallpaperType: 'dynamic',
        dynamicWallpaperId: 'aurora',
        dynamicWallpaperConfig: '{"speed":1.0}',
        knownGroupPhotoGuid: 'known-photo-guid',
        serverGroupPhotoGuid: 'server-photo-guid',
      );

      final map = original.toMap();
      final restored = Chat.fromMap(map);

      expect(restored.id, 10);
      expect(restored.guid, 'iMessage;+;chat12345');
      expect(restored.chatIdentifier, 'chat12345');
      expect(restored.isArchived, isTrue);
      expect(restored.muteType, 'mute_individuals');
      expect(restored.muteArgs, 'until=1700099999');
      expect(restored.isPinned, isTrue);
      expect(restored.hasUnreadMessage, isTrue);
      expect(restored.displayName, 'Project Crew');
      expect(restored.customAvatarPath, '/avatars/crew.png');
      expect(restored.customBackgroundPath, '/bg/crew.jpg');
      expect(restored.pinIndex, 2);
      expect(restored.latestMessageId, 404);
      expect(restored.latestMessageDate, latestDate);
      expect(restored.handles.length, 2);
      expect(restored.handles[0].address, '+15551112222');
      expect(restored.handles[1].address, 'bob@example.com');
      expect(restored.customGroupIds, [3, 7]);
      expect(restored.autoSendReadReceipts, isTrue);
      expect(restored.autoSendTypingIndicators, isFalse);
      expect(restored.textFieldText, 'Draft text');
      expect(restored.textFieldRuns, '[{"start":0,"end":5}]');
      expect(restored.textFieldAttachments, ['/tmp/a.png', '/tmp/b.jpg']);
      expect(restored.dateDeleted, deletedDate);
      expect(restored.style, 43);
      expect(restored.lockChatName, isTrue);
      expect(restored.lockChatIcon, isTrue);
      expect(restored.lastReadMessageGuid, 'msg-last-read');
      expect(restored.customThemeLight, 'LightTheme');
      expect(restored.customThemeDark, 'DarkTheme');
      expect(restored.wallpaperType, 'dynamic');
      expect(restored.dynamicWallpaperId, 'aurora');
      expect(restored.dynamicWallpaperConfig, '{"speed":1.0}');
      expect(restored.knownGroupPhotoGuid, 'known-photo-guid');
      expect(restored.serverGroupPhotoGuid, 'server-photo-guid');
    });

    test('fromMap hydrates lastMessage and supports alias keys', () {
      final msgDate = DateTime.fromMillisecondsSinceEpoch(1700001234000);
      final chat = Chat.fromMap({
        'id': 55,
        'guid': 'SMS;-;+15550001111',
        'handles': [
          {'id': 9, 'address': '+15550001111', 'service': 'SMS'},
        ],
        'lastMessage': {
          'id': 999,
          'guid': 'msg-999',
          'text': 'Hello',
          'dateCreated': msgDate.millisecondsSinceEpoch,
        },
        'customAvatarPath': '/av.png',
        'pinIndex': 1,
      });

      expect(chat.id, 55);
      expect(chat.handles.single.address, '+15550001111');
      expect(chat.latestMessage?.guid, 'msg-999');
      expect(chat.latestMessageId, 999);
      expect(chat.latestMessageDate, msgDate);
      expect(chat.customAvatarPath, '/av.png');
      expect(chat.pinIndex, 1);
    });

    test('copyWith updates fields and defensively copies lists without mutating original', () {
      final original = Chat(
        id: 1,
        guid: 'iMessage;-;alice@example.com',
        displayName: 'Alice',
        isPinned: false,
        handles: [Handle(id: 1, address: 'alice@example.com')],
        customGroupIds: [10],
        textFieldAttachments: ['/a.jpg'],
      );

      final updated = original.copyWith(
        id: 2,
        displayName: 'Alice Updated',
        isPinned: true,
        pinIndex: 0,
      );

      updated.handles.add(Handle(id: 2, address: 'bob@example.com'));
      updated.customGroupIds.add(20);
      updated.textFieldAttachments.add('/b.jpg');

      expect(updated.id, 2);
      expect(updated.displayName, 'Alice Updated');
      expect(updated.isPinned, isTrue);
      expect(updated.pinIndex, 0);

      expect(original.id, 1);
      expect(original.displayName, 'Alice');
      expect(original.isPinned, isFalse);
      expect(original.pinIndex, isNull);
      expect(original.handles.length, 1);
      expect(original.customGroupIds, [10]);
      expect(original.textFieldAttachments, ['/a.jpg']);
    });

    test('peopleIn deduplicates by address while preserving first-seen order', () {
      final h1 = Handle(id: 1, address: '+15551112222', service: 'iMessage');
      final h2 = Handle(id: 2, address: 'alice@example.com', service: 'iMessage');
      final h3 = Handle(id: 3, address: '+15551112222', service: 'SMS');
      final h4 = Handle(id: 4, address: '+15553334444', service: 'iMessage');
      final h5 = Handle(id: 5, address: 'alice@example.com', service: 'SMS');

      final deduped = Chat.peopleIn([h1, h2, h3, h4, h5]);
      expect(deduped.map((h) => h.id).toList(), [1, 2, 4]);
      expect(deduped.map((h) => h.address).toList(), ['+15551112222', 'alice@example.com', '+15553334444']);

      final chat = Chat(guid: 'any;+;chat1', handles: [h1, h2, h3, h4, h5]);
      expect(chat.handles.length, 5);
      expect(chat.people.map((h) => h.id).toList(), [1, 2, 4]);
    });

    test('getTitle prefers non-empty displayName and derives fallback subtitles', () {
      Handle named(String addr, String first) => Handle(
        address: addr,
        contacts: [ContactV2(displayName: '$first Last', nativeContactId: addr, firstName: first)],
      );

      final withName = Chat(guid: 'iMessage;+;g1', displayName: 'Weekend Trip', handles: [named('a@x.com', 'Alice')]);
      expect(withName.getTitle(), 'Weekend Trip');

      final whitespaceName = Chat(
        guid: 'iMessage;-;a@x.com',
        displayName: '   ',
        handles: [named('a@x.com', 'Alice')],
      );
      expect(whitespaceName.getTitle(), 'Alice');

      final bizChat = Chat(guid: 'iMessage;-;urn:biz:apple', chatIdentifier: 'urn:biz:apple');
      expect(bizChat.getTitle(), 'Business Chat');

      final emptyChat = Chat(guid: 'iMessage;-;fallback', chatIdentifier: '+15550001111');
      expect(emptyChat.getTitle(), '+15550001111');

      final twoPeople = Chat(guid: 'iMessage;+;g2', handles: [named('a@x.com', 'Alice'), named('b@x.com', 'Bob')]);
      expect(twoPeople.getTitle(), 'Alice & Bob');

      final fourPeople = Chat(
        guid: 'iMessage;+;g4',
        handles: [
          named('a@x.com', 'Alice'),
          named('b@x.com', 'Bob'),
          named('c@x.com', 'Carol'),
          named('d@x.com', 'Dave'),
        ],
      );
      expect(fourPeople.getTitle(), 'Alice, Bob, Carol & Dave');

      final fivePeople = Chat(
        guid: 'iMessage;+;g5',
        handles: [
          named('a@x.com', 'Alice'),
          named('b@x.com', 'Bob'),
          named('c@x.com', 'Carol'),
          named('d@x.com', 'Dave'),
          named('e@x.com', 'Eve'),
        ],
      );
      expect(fivePeople.getTitle(), 'Alice, Bob, Carol & 2 others');
    });

    test('isGroup uses style when set and falls back to deduplicated people count', () {
      final singleAddrMerged = [
        Handle(id: 1, address: '+15551112222', service: 'iMessage'),
        Handle(id: 2, address: '+15551112222', service: 'SMS'),
      ];
      final twoDistinct = [
        Handle(id: 1, address: '+15551112222', service: 'iMessage'),
        Handle(id: 2, address: '+15553334444', service: 'iMessage'),
      ];

      expect(Chat(guid: 'any;+;1', style: 43, handles: [singleAddrMerged.first]).isGroup, isTrue);
      expect(Chat(guid: 'any;-;2', style: 45, handles: twoDistinct).isGroup, isFalse);
      expect(Chat(guid: 'any;-;3', handles: singleAddrMerged).isGroup, isFalse);
      expect(Chat(guid: 'any;+;4', handles: twoDistinct).isGroup, isTrue);
    });

    test('sort orders pinned with pinIndex, pinned without index, then newest latestMessageDate', () {
      final t1 = DateTime.fromMillisecondsSinceEpoch(1000);
      final t2 = DateTime.fromMillisecondsSinceEpoch(2000);
      final t3 = DateTime.fromMillisecondsSinceEpoch(3000);
      final t4 = DateTime.fromMillisecondsSinceEpoch(4000);

      final pin0 = Chat(guid: 'pin0', isPinned: true, pinIndex: 0, latestMessageDate: t1);
      final pin1 = Chat(guid: 'pin1', isPinned: true, pinIndex: 1, latestMessageDate: t4);
      final pinNoIndexNew = Chat(guid: 'pin-new', isPinned: true, latestMessageDate: t3);
      final pinNoIndexOld = Chat(guid: 'pin-old', isPinned: true, latestMessageDate: t2);
      final unpinnedNew = Chat(guid: 'unpinned-new', isPinned: false, latestMessageDate: t4);
      final unpinnedOld = Chat(guid: 'unpinned-old', isPinned: false, latestMessageDate: t1);
      final unpinnedNullDate = Chat(guid: 'unpinned-null', isPinned: false);

      final chats = [unpinnedNullDate, unpinnedOld, pinNoIndexOld, pin1, unpinnedNew, pin0, pinNoIndexNew]
        ..sort(Chat.sort);

      expect(
        chats.map((c) => c.guid).toList(),
        ['pin0', 'pin1', 'pin-new', 'pin-old', 'unpinned-new', 'unpinned-old', 'unpinned-null'],
      );
    });
  });

  group('Message', () {
    test('toMap / fromMap round-trip preserves schedule, attributedBody, payloadData, and metadata', () {
      final created = DateTime.fromMillisecondsSinceEpoch(1700000000000);
      final delivered = DateTime.fromMillisecondsSinceEpoch(1700000005000);
      final read = DateTime.fromMillisecondsSinceEpoch(1700000010000);
      final played = DateTime.fromMillisecondsSinceEpoch(1700000020000);
      final edited = DateTime.fromMillisecondsSinceEpoch(1700000030000);
      final deleted = DateTime.fromMillisecondsSinceEpoch(1700000040000);

      final original = Message(
        id: 101,
        originalROWID: 5001,
        guid: 'msg-guid-1',
        chatId: 42,
        handleFk: 7,
        handleId: 77,
        otherHandle: 88,
        text: 'Hello scheduled world',
        subject: 'Reminder',
        country: 'US',
        error: 3,
        errorMessage: 'Delivery failed',
        dateCreated: created,
        dateDelivered: delivered,
        dateRead: read,
        isDelivered: true,
        isFromMe: true,
        hasDdResults: true,
        datePlayed: played,
        hasEffectPlayed: true,
        itemType: 0,
        groupTitle: 'Group',
        groupActionType: 1,
        balloonBundleId: 'com.apple.messages.URLBalloonProvider',
        associatedMessageGuid: 'orig-guid',
        associatedMessagePart: 2,
        associatedMessageType: '2006',
        associatedMessageEmoji: '🔥',
        expressiveSendStyleId: 'com.apple.messages.effect.CKConfettiEffect',
        scheduleType: Message.sendLaterType,
        scheduleState: 2,
        handle: Handle(id: 7, originalROWID: 77, address: '+15551234567', service: 'iMessage'),
        attachments: [Attachment(id: 9, guid: 'att-9', mimeType: 'image/jpeg', transferName: 'pic.jpg')],
        hasAttachments: true,
        hasReactions: true,
        dateDeleted: deleted,
        metadata: {'source': 'sync', 'retries': 2},
        threadOriginatorGuid: 'thread-root',
        threadOriginatorPart: '0:0:5',
        attributedBody: [
          AttributedBody(
            string: 'Hello scheduled world',
            runs: [
              Run(
                range: [0, 5],
                attributes: Attributes(messagePart: 0, mention: '+15551234567'),
              ),
            ],
          ),
        ],
        messageSummaryInfo: [
          MessageSummaryInfo(
            retractedParts: [1],
            editedContent: {},
            originalTextRange: {
              '0': [0, 5],
            },
            editedParts: [0],
          ),
        ],
        payloadData: PayloadData(
          type: PayloadType.url,
          urlData: [
            UrlPreviewData(
              url: 'https://bluebubbles.app',
              originalUrl: 'https://bluebubbles.app',
              title: 'BlueBubbles',
              summary: 'iMessage everywhere',
              siteName: 'BlueBubbles',
            ),
          ],
        ),
        hasApplePayloadData: true,
        dateEdited: edited,
        wasDeliveredQuietly: true,
        didNotifyRecipient: true,
        isBookmarked: true,
      );

      final map = original.toMap();
      final restored = Message.fromMap(map);

      expect(restored.id, 101);
      expect(restored.originalROWID, 5001);
      expect(restored.guid, 'msg-guid-1');
      expect(restored.chatId, 42);
      expect(restored.handleFk, 7);
      expect(restored.handleId, 77);
      expect(restored.otherHandle, 88);
      expect(restored.text, 'Hello scheduled world');
      expect(restored.subject, 'Reminder');
      expect(restored.country, 'US');
      expect(restored.error, 3);
      expect(restored.errorMessage, 'Delivery failed');
      expect(restored.dateCreated, created);
      expect(restored.dateDelivered, delivered);
      expect(restored.dateRead, read);
      expect(restored.isDelivered, isTrue);
      expect(restored.isFromMe, isTrue);
      expect(restored.hasDdResults, isTrue);
      expect(restored.datePlayed, played);
      expect(restored.hasEffectPlayed, isTrue);
      expect(restored.itemType, 0);
      expect(restored.groupTitle, 'Group');
      expect(restored.groupActionType, 1);
      expect(restored.balloonBundleId, 'com.apple.messages.URLBalloonProvider');
      expect(restored.associatedMessageGuid, 'orig-guid');
      expect(restored.associatedMessagePart, 2);
      expect(restored.associatedMessageType, '2006');
      expect(restored.associatedMessageEmoji, '🔥');
      expect(restored.expressiveSendStyleId, 'com.apple.messages.effect.CKConfettiEffect');
      expect(restored.scheduleType, Message.sendLaterType);
      expect(restored.scheduleState, 2);
      expect(restored.handle?.address, '+15551234567');
      expect(restored.attachments.single.guid, 'att-9');
      expect(restored.hasAttachments, isTrue);
      expect(restored.hasReactions, isTrue);
      expect(restored.dateDeleted, deleted);
      expect(restored.metadata, {'source': 'sync', 'retries': 2});
      expect(restored.threadOriginatorGuid, 'thread-root');
      expect(restored.threadOriginatorPart, '0:0:5');
      expect(restored.attributedBody.single.string, 'Hello scheduled world');
      expect(restored.attributedBody.single.runs.single.attributes?.mention, '+15551234567');
      expect(restored.messageSummaryInfo.single.retractedParts, [1]);
      expect(restored.messageSummaryInfo.single.editedParts, [0]);
      expect(restored.payloadData?.type, PayloadType.url);
      expect(restored.payloadData?.urlData?.single.title, 'BlueBubbles');
      expect(restored.payloadData?.urlData?.single.url, 'https://bluebubbles.app');
      expect(restored.hasApplePayloadData, isTrue);
      expect(restored.dateEdited, edited);
      expect(restored.wasDeliveredQuietly, isTrue);
      expect(restored.didNotifyRecipient, isTrue);
      expect(restored.isBookmarked, isTrue);
    });

    test('isDelivered is true whenever dateDelivered is set or flag is true', () {
      final undelivered = Message(guid: 'm1', dateCreated: DateTime(2025));
      expect(undelivered.isDelivered, isFalse);
      expect(undelivered.indicatorToShow, MessageStatusIndicator.SENT);

      final flagOnly = Message(guid: 'm2', isDelivered: true);
      expect(flagOnly.isDelivered, isTrue);
      expect(flagOnly.indicatorToShow, MessageStatusIndicator.DELIVERED);

      final withDate = Message(guid: 'm3', isDelivered: false, dateDelivered: DateTime(2025, 1, 2));
      expect(withDate.isDelivered, isTrue);
      withDate.isDelivered = false;
      expect(withDate.isDelivered, isTrue);
      expect(withDate.indicatorToShow, MessageStatusIndicator.DELIVERED);

      final scheduled = Message(
        guid: 'm4',
        isDelivered: true,
        dateDelivered: DateTime(2025, 1, 2),
        scheduleType: Message.sendLaterType,
        scheduleState: 2,
      );
      expect(scheduled.indicatorToShow, MessageStatusIndicator.NONE);
    });

    test('scheduleUpdateFrom enforces Send Later state transitions and stale-copy rejection', () {
      final past = DateTime.now().subtract(const Duration(minutes: 10));
      final future = DateTime.now().add(const Duration(minutes: 10));

      final ordinaryA = Message(guid: 'g1', dateCreated: past);
      final ordinaryB = Message(guid: 'g1', dateCreated: past);
      final pending = Message(
        guid: 'g1',
        dateCreated: future,
        scheduleType: Message.sendLaterType,
        scheduleState: 2,
      );
      final refused = Message(
        guid: 'g1',
        dateCreated: future,
        scheduleType: Message.sendLaterType,
        scheduleState: 4,
      );
      final canceled = Message(
        guid: 'g1',
        dateCreated: future,
        dateDeleted: DateTime.now(),
        scheduleType: Message.sendLaterType,
        scheduleState: 2,
      );

      expect(pending.isSendLater, isTrue);
      expect(pending.isPendingSendLater, isTrue);
      expect(pending.isRefusedSendLater, isFalse);
      expect(refused.isRefusedSendLater, isTrue);
      expect(canceled.isPendingSendLater, isFalse);

      // Neither is Send Later
      expect(ordinaryA.scheduleUpdateFrom(ordinaryB), ScheduleUpdate.none);
      // Stored is Send Later, incoming is sent (ordinary)
      expect(pending.scheduleUpdateFrom(ordinaryB), ScheduleUpdate.apply);
      expect(canceled.scheduleUpdateFrom(ordinaryB), ScheduleUpdate.apply);
      // Stored is canceled, incoming is still Send Later -> stale
      expect(canceled.scheduleUpdateFrom(pending), ScheduleUpdate.stale);
      // Stored is active Send Later, incoming updates schedule -> apply
      expect(pending.scheduleUpdateFrom(refused), ScheduleUpdate.apply);
      // Stored is ordinary (already sent) dated in past, incoming is late Send Later -> stale
      expect(ordinaryA.scheduleUpdateFrom(pending), ScheduleUpdate.stale);
      // Stored is ordinary with different guid (temp -> real swap) -> apply
      expect(Message(guid: 'temp-1234', dateCreated: past).scheduleUpdateFrom(pending), ScheduleUpdate.apply);
      // Stored is ordinary dated >1m in the future (pre-Send-Later app copy) -> apply
      expect(Message(guid: 'g1', dateCreated: future).scheduleUpdateFrom(pending), ScheduleUpdate.apply);
    });

    test('takeScheduleFrom updates date backwards, text without dateEdited, and schedule fields', () {
      final dueLater = DateTime(2026, 6, 1, 12, 0);
      final sentEarlier = DateTime(2026, 6, 1, 10, 0);
      final stored = Message(
        guid: 'sl-1',
        text: 'Original draft',
        dateCreated: dueLater,
        scheduleType: Message.sendLaterType,
        scheduleState: 2,
        country: 'US',
      );
      final incoming = Message(
        guid: 'sl-1',
        text: 'Edited before send',
        dateCreated: sentEarlier,
        scheduleType: null,
        scheduleState: null,
      );

      stored.takeScheduleFrom(incoming);

      expect(stored.dateCreated, sentEarlier);
      expect(stored.text, 'Edited before send');
      expect(stored.dateEdited, isNull);
      expect(stored.scheduleType, isNull);
      expect(stored.scheduleState, isNull);
      expect(stored.country, 'US');
    });

    test('merge applies Send Later updates and ignores stale late Send Later copies', () {
      final past = DateTime.now().subtract(const Duration(minutes: 5));
      final future = DateTime.now().add(const Duration(hours: 2));
      final rescheduledEarlier = DateTime.now().add(const Duration(hours: 1));

      // Rescheduled earlier + text updated
      final storedPending = Message(
        guid: 'sl-merge',
        text: 'Before',
        dateCreated: future,
        scheduleType: Message.sendLaterType,
        scheduleState: 2,
      );
      final incomingRescheduled = Message(
        guid: 'sl-merge',
        text: 'After',
        dateCreated: rescheduledEarlier,
        scheduleType: Message.sendLaterType,
        scheduleState: 1,
      );
      final merged = Message.merge(storedPending, incomingRescheduled);
      expect(identical(merged, storedPending), isTrue);
      expect(merged.dateCreated, rescheduledEarlier);
      expect(merged.text, 'After');
      expect(merged.scheduleState, 1);

      // Already-sent ordinary message ignores stale Send Later copy
      final alreadySent = Message(guid: 'sl-sent', text: 'Final sent', dateCreated: past);
      final staleCopy = Message(
        guid: 'sl-sent',
        text: 'Stale scheduled text',
        dateCreated: future,
        scheduleType: Message.sendLaterType,
        scheduleState: 2,
      );
      final kept = Message.merge(alreadySent, staleCopy);
      expect(kept.text, 'Final sent');
      expect(kept.dateCreated, past);
      expect(kept.scheduleType, isNull);
    });

    test('mergeOnto preserves newer schedule date/text, drops stale formatting, and rejects stale copies', () {
      final past = DateTime.now().subtract(const Duration(minutes: 5));
      final dueLater = DateTime.now().add(const Duration(hours: 3));
      final sentEarlier = DateTime.now().add(const Duration(hours: 1));

      // Stale newer copy returns older unchanged
      final olderSent = Message(id: 5, guid: 'm-onto', text: 'Sent', dateCreated: past);
      final staleNewer = Message(
        guid: 'm-onto',
        text: 'Old draft',
        dateCreated: dueLater,
        scheduleType: Message.sendLaterType,
        scheduleState: 2,
      );
      expect(identical(Message.mergeOnto(staleNewer, olderSent), olderSent), isTrue);

      // Apply: newer moved earlier and changed text -> older attributedBody is NOT carried over
      final olderBody = [AttributedBody(string: 'Old draft', runs: [Run(range: [0, 9])])];
      final olderPending = Message(
        id: 8,
        guid: 'm-onto-2',
        text: 'Old draft',
        dateCreated: dueLater,
        scheduleType: Message.sendLaterType,
        scheduleState: 2,
        attributedBody: olderBody,
      );
      final newerSentChanged = Message(
        guid: 'm-onto-2',
        text: 'New final text',
        dateCreated: sentEarlier,
      );
      final applied = Message.mergeOnto(newerSentChanged, olderPending);
      expect(applied.id, 8);
      expect(applied.dateCreated, sentEarlier);
      expect(applied.text, 'New final text');
      expect(applied.attributedBody, isEmpty);

      // Apply: newer has same text with empty body -> keeps older attributedBody
      final newerSentSameText = Message(
        guid: 'm-onto-2',
        text: 'Old draft',
        dateCreated: sentEarlier,
      );
      final appliedSame = Message.mergeOnto(newerSentSameText, olderPending);
      expect(appliedSame.dateCreated, sentEarlier);
      expect(appliedSame.attributedBody.single.string, 'Old draft');
    });

    test('copyWith updates fields and defensively copies collections without mutating original', () {
      final original = Message(
        id: 1,
        guid: 'orig',
        text: 'Hello',
        isDelivered: true,
        scheduleType: Message.sendLaterType,
        scheduleState: 2,
        attachments: [Attachment(guid: 'a1')],
        metadata: {'k': 'v1'},
      );

      final copy = original.copyWith(
        id: 2,
        text: 'Updated',
        scheduleState: 3,
        isBookmarked: true,
      );
      copy.attachments.add(Attachment(guid: 'a2'));
      copy.metadata!['k'] = 'v2';

      expect(copy.id, 2);
      expect(copy.text, 'Updated');
      expect(copy.isDelivered, isTrue);
      expect(copy.scheduleType, Message.sendLaterType);
      expect(copy.scheduleState, 3);
      expect(copy.isBookmarked, isTrue);

      expect(original.id, 1);
      expect(original.text, 'Hello');
      expect(original.scheduleState, 2);
      expect(original.isBookmarked, isFalse);
      expect(original.attachments.length, 1);
      expect(original.metadata, {'k': 'v1'});
    });
  });

  group('Attachment', () {
    test('toMap / fromMap round-trip preserves metadata, exif, stickerPlacement, and flags', () {
      final placement = {
        'xScalar': 0.25,
        'yScalar': 0.75,
        'scale': 1.2,
        'rotation': 0.5,
        'parentPreviewWidth': 240.0,
      };
      final original = Attachment(
        id: 21,
        originalROWID: 3021,
        guid: 'at_0_abc',
        messageId: 77,
        uti: 'public.jpeg',
        mimeType: 'image/jpeg',
        isOutgoing: true,
        transferName: 'photo.jpg',
        totalBytes: 2048000,
        height: 1080,
        width: 1920,
        webUrl: 'https://example.com/photo.jpg',
        metadata: {'_orientation': 6, '_raw_width': 1920, '_raw_height': 1080},
        exif: {'Make': 'Apple', 'Model': 'iPhone'},
        stickerPlacement: placement,
        originalGuid: 'at_0_orig',
        hasLivePhoto: true,
        isDownloaded: true,
      );

      final map = original.toMap();
      final restored = Attachment.fromMap(map);

      expect(restored.id, 21);
      expect(restored.originalROWID, 3021);
      expect(restored.guid, 'at_0_abc');
      expect(restored.messageId, 77);
      expect(restored.uti, 'public.jpeg');
      expect(restored.mimeType, 'image/jpeg');
      expect(restored.isOutgoing, isTrue);
      expect(restored.transferName, 'photo.jpg');
      expect(restored.totalBytes, 2048000);
      expect(restored.height, 1080);
      expect(restored.width, 1920);
      expect(restored.webUrl, 'https://example.com/photo.jpg');
      expect(restored.metadata, {'_orientation': 6, '_raw_width': 1920, '_raw_height': 1080});
      expect(restored.exif, {'Make': 'Apple', 'Model': 'iPhone'});
      expect(restored.stickerPlacement, placement);
      expect(restored.originalGuid, 'at_0_orig');
      expect(restored.hasLivePhoto, isTrue);
      expect(restored.isDownloaded, isTrue);

      final caf = Attachment.fromMap({'guid': 'caf-1', 'transferName': 'voice.caf'});
      expect(caf.mimeType, 'audio/caf');
    });

    test('copyWith updates fields and defensively copies maps without mutating original', () {
      final original = Attachment(
        id: 1,
        guid: 'att-1',
        mimeType: 'image/png',
        width: 800,
        height: 600,
        metadata: {'a': 1},
        exif: {'iso': 100},
        stickerPlacement: {
          'xScalar': 0.1,
          'yScalar': 0.2,
          'scale': 1.0,
          'rotation': 0.0,
          'parentPreviewWidth': 200.0,
        },
      );

      final copy = original.copyWith(id: 2, isDownloaded: true, hasLivePhoto: true);
      copy.metadata!['a'] = 2;
      copy.exif!['iso'] = 400;
      copy.stickerPlacement!['scale'] = 2.0;

      expect(copy.id, 2);
      expect(copy.isDownloaded, isTrue);
      expect(copy.hasLivePhoto, isTrue);

      expect(original.id, 1);
      expect(original.isDownloaded, isFalse);
      expect(original.hasLivePhoto, isFalse);
      expect(original.metadata, {'a': 1});
      expect(original.exif, {'iso': 100});
      expect(original.stickerPlacement!['scale'], 1.0);
    });

    test('MIME helpers classify image, video, audio, and gif accurately', () {
      final jpeg = Attachment(mimeType: 'image/jpeg');
      expect(jpeg.isImage, isTrue);
      expect(jpeg.isVideo, isFalse);
      expect(jpeg.isAudio, isFalse);
      expect(jpeg.isGif, isFalse);
      expect(jpeg.canCompress, isTrue);

      final gif = Attachment(mimeType: 'image/gif');
      expect(gif.isImage, isTrue);
      expect(gif.isGif, isTrue);
      expect(gif.canCompress, isFalse);

      final video = Attachment(mimeType: 'video/mp4');
      expect(video.isVideo, isTrue);
      expect(video.isImage, isFalse);
      expect(video.isAudio, isFalse);
      expect(video.isGif, isFalse);

      final audio = Attachment(mimeType: 'audio/caf');
      expect(audio.isAudio, isTrue);
      expect(audio.isImage, isFalse);
      expect(audio.isVideo, isFalse);

      final none = Attachment();
      expect(none.isImage, isFalse);
      expect(none.isVideo, isFalse);
      expect(none.isAudio, isFalse);
      expect(none.isGif, isFalse);
    });

    test('EXIF orientation swaps display dimensions for orientations 5-8 and updates aspectRatio', () {
      for (final orientation in [1, 2, 3, 4]) {
        final att = Attachment(
          width: 4000,
          height: 3000,
          metadata: {'_orientation': orientation},
        );
        expect(att.orientation, orientation);
        expect(att.orientationSwapsDimensions, isFalse);
        expect(att.displayWidth, 4000);
        expect(att.displayHeight, 3000);
        expect(att.aspectRatio, closeTo(4000 / 3000, 1e-9));
      }

      for (final orientation in [5, 6, 7, 8]) {
        final att = Attachment(
          width: 4000,
          height: 3000,
          metadata: {'_orientation': orientation, '_raw_width': 2000, '_raw_height': 1000},
        );
        expect(att.orientation, orientation);
        expect(att.orientationSwapsDimensions, isTrue);
        expect(att.rawWidth, 2000);
        expect(att.rawHeight, 1000);
        expect(att.displayWidth, 1000);
        expect(att.displayHeight, 2000);
        expect(att.aspectRatio, closeTo(0.5, 1e-9));
      }

      // Metadata width/height fallback when raw dimensions are absent
      final serverMetaOnly = Attachment(metadata: {'width': 640, 'height': 320});
      expect(serverMetaOnly.hasValidSize, isTrue);
      expect(serverMetaOnly.aspectRatio, closeTo(2.0, 1e-9));

      // Default fallback aspectRatio when no valid size exists
      final unsized = Attachment();
      expect(unsized.hasValidSize, isFalse);
      expect(unsized.aspectRatio, 0.78);
    });
  });

  group('Handle', () {
    test('toMap / fromMap round-trip preserves fields and ROWID fallback', () {
      final original = Handle(
        id: 14,
        originalROWID: 214,
        address: '+15551234567',
        formattedAddress: '+1 555-123-4567',
        service: 'SMS',
        country: 'US',
        color: '#FF00AA',
        defaultPhone: '+15551234567',
        defaultEmail: 'user@example.com',
      );

      final map = original.toMap();
      final restored = Handle.fromMap(map);

      expect(restored, equals(original));
      expect(restored.hashCode, equals(original.hashCode));
      expect(restored.uniqueAddressAndService, '+15551234567/SMS');

      final fromServer = Handle.fromMap({
        'ROWID': 88,
        'address': 'alice@example.com',
        'contacts': [
          {'displayName': 'Alice', 'nativeContactId': 'srv-1'},
        ],
      });
      expect(fromServer.id, 88);
      expect(fromServer.originalROWID, 88);
      expect(fromServer.service, 'iMessage');
      expect(fromServer.uniqueAddressAndService, 'alice@example.com/iMessage');
      expect(fromServer.contacts.single.displayName, 'Alice');
    });

    test('copyWith updates fields, recomputes uniqueAddressAndService, and copies contacts', () {
      final contact = ContactV2(displayName: 'Alice', nativeContactId: 'n1', isNative: true);
      final original = Handle(
        id: 1,
        address: '+15551112222',
        service: 'iMessage',
        country: 'US',
        contacts: [contact],
      );

      final updated = original.copyWith(address: '+15559998888', service: 'SMS', color: '#123456');
      updated.contacts.clear();

      expect(updated.address, '+15559998888');
      expect(updated.service, 'SMS');
      expect(updated.uniqueAddressAndService, '+15559998888/SMS');
      expect(updated.color, '#123456');

      expect(original.address, '+15551112222');
      expect(original.service, 'iMessage');
      expect(original.uniqueAddressAndService, '+15551112222/iMessage');
      expect(original.contacts.length, 1);
    });

    test('displayName prioritizes native contact over server contact and falls back cleanly', () {
      final serverContact = ContactV2(
        displayName: 'Server Alice',
        nativeContactId: 'srv-1',
        isNative: false,
        nickname: 'SrvNick',
        firstName: 'ServerFirst',
      );
      final nativeWithNick = ContactV2(
        displayName: 'Native Alice Smith',
        nativeContactId: 'nat-1',
        isNative: true,
        nickname: 'Ali',
      );
      final nativeNoNick = ContactV2(
        displayName: 'Native Alice Smith',
        nativeContactId: 'nat-2',
        isNative: true,
      );

      // Native nickname wins even when server contact appears first
      final h1 = Handle(address: '+15551234567', contacts: [serverContact, nativeWithNick]);
      expect(h1.displayName, 'Ali');

      // Native displayName wins over server nickname when native has no nickname
      final h2 = Handle(address: '+15551234567', contacts: [serverContact, nativeNoNick]);
      expect(h2.displayName, 'Native Alice Smith');

      // Server-only falls back to contacts.first.computedDisplayName
      final h3 = Handle(address: '+15551234567', contacts: [serverContact]);
      expect(h3.displayName, 'SrvNick');

      // No contacts: business, email, formattedAddress
      expect(Handle(address: 'urn:biz:12345').displayName, 'Business');
      expect(Handle(address: 'alice@example.com').displayName, 'alice@example.com');
      expect(Handle(address: '+15551234567', formattedAddress: '(555) 123-4567').displayName, '(555) 123-4567');
    });

    test('reactionDisplayName selects nickname or firstName across linked contacts', () {
      final displayOnly = ContactV2(displayName: 'Mac Card', nativeContactId: 'c1');
      final withFirst = ContactV2(displayName: 'Bob Jones', nativeContactId: 'c2', firstName: 'Bob');
      final withNick = ContactV2(displayName: 'Bob Jones', nativeContactId: 'c3', firstName: 'Bob', nickname: 'Bobby');

      expect(Handle(address: '+15551112222', contacts: [displayOnly, withFirst]).reactionDisplayName, 'Bob');
      expect(Handle(address: '+15551112222', contacts: [withNick, withFirst]).reactionDisplayName, 'Bobby');
      expect(Handle(address: '+15551112222', contacts: [displayOnly]).reactionDisplayName, 'Mac Card');

      expect(Handle(address: 'urn:biz:shop').reactionDisplayName, 'Business');
      expect(Handle(address: 'bob@example.com').reactionDisplayName, 'bob@example.com');
      expect(
        Handle(address: '+15551112222', formattedAddress: '+1 555-111-2222').reactionDisplayName,
        '+1 555-111-2222',
      );
      expect(Handle(address: '+15551112222').reactionDisplayName, '+15551112222');
    });
  });

  group('ContactV2', () {
    test('toMap / fromMap round-trip preserves all fields and structured phones/emails', () {
      final original = ContactV2(
        id: 5,
        displayName: 'Jane Doe',
        nativeContactId: 'native-42',
        isNative: true,
        avatarPath: '/avatars/jane.jpg',
        addresses: ['+15552223333', 'jane@example.com'],
        nickname: 'Janie',
        firstName: 'Jane',
        lastName: 'Doe',
        middleName: 'M',
        namePrefix: 'Dr.',
        nameSuffix: 'PhD',
        company: 'Acme Corp',
        phoneNumbers: [
          const ContactPhone(number: '+1 555-222-3333', label: 'mobile'),
          const ContactPhone(number: '555-444-5555', label: 'work'),
        ],
        emailAddresses: [
          const ContactEmail(address: 'jane@example.com', label: 'work'),
        ],
        handleIds: [10, 11],
      );

      final restored = ContactV2.fromMap(original.toMap());

      expect(restored, equals(original));
      expect(restored.hashCode, equals(original.hashCode));
      expect(restored.id, 5);
      expect(restored.isNative, isTrue);
      expect(restored.nickname, 'Janie');
      expect(restored.firstName, 'Jane');
      expect(restored.lastName, 'Doe');
      expect(restored.middleName, 'M');
      expect(restored.namePrefix, 'Dr.');
      expect(restored.nameSuffix, 'PhD');
      expect(restored.company, 'Acme Corp');
      expect(restored.phoneNumbers, original.phoneNumbers);
      expect(restored.emailAddresses, original.emailAddresses);
      expect(restored.handleIds, [10, 11]);
    });

    test('copyWith updates fields and defensively copies lists without mutating original', () {
      final original = ContactV2(
        id: 1,
        displayName: 'Jane Doe',
        nativeContactId: 'n-1',
        addresses: ['jane@example.com'],
        phoneNumbers: [const ContactPhone(number: '5551234', label: 'home')],
        emailAddresses: [const ContactEmail(address: 'jane@example.com', label: 'home')],
        handleIds: [3],
      );

      final copy = original.copyWith(id: 2, displayName: 'Jane Updated', isNative: true, nickname: 'JD');
      copy.addresses.add('+15550000000');
      copy.phoneNumbers.clear();
      copy.emailAddresses.clear();
      copy.handleIds.add(9);

      expect(copy.id, 2);
      expect(copy.displayName, 'Jane Updated');
      expect(copy.isNative, isTrue);
      expect(copy.nickname, 'JD');

      expect(original.id, 1);
      expect(original.displayName, 'Jane Doe');
      expect(original.isNative, isFalse);
      expect(original.nickname, isNull);
      expect(original.addresses, ['jane@example.com']);
      expect(original.phoneNumbers.length, 1);
      expect(original.emailAddresses.length, 1);
      expect(original.handleIds, [3]);
    });

    test('computedDisplayName prefers nickname, then first + last, then displayName', () {
      expect(
        ContactV2(
          displayName: 'Raw Display',
          nativeContactId: '1',
          nickname: 'Nick',
          firstName: 'First',
          lastName: 'Last',
        ).computedDisplayName,
        'Nick',
      );
      expect(
        ContactV2(
          displayName: 'Raw Display',
          nativeContactId: '2',
          nickname: '',
          firstName: 'First',
          lastName: 'Last',
        ).computedDisplayName,
        'First Last',
      );
      expect(
        ContactV2(displayName: 'Raw Display', nativeContactId: '3', firstName: 'OnlyFirst').computedDisplayName,
        'OnlyFirst',
      );
      expect(
        ContactV2(displayName: 'Raw Display', nativeContactId: '4', lastName: 'OnlyLast').computedDisplayName,
        'OnlyLast',
      );
      expect(ContactV2(displayName: 'Raw Display', nativeContactId: '5').computedDisplayName, 'Raw Display');
    });

    test('normalizePhoneNumber strips non-digits while preserving leading plus', () {
      expect(ContactV2.normalizePhoneNumber('+1 (555) 123-4567'), '+15551234567');
      expect(ContactV2.normalizePhoneNumber('555.987.6543'), '5559876543');
      expect(ContactV2.normalizePhoneNumber('  (800) 555-0199 ext 4  '), '80055501994');
    });

    test('hasMatchingAddress normalizes both phone numbers and email addresses', () {
      final contact = ContactV2(
        displayName: 'Alex',
        nativeContactId: 'c-1',
        addresses: ['+1 (555) 333-4444', 'Alex.Smith@Example.COM'],
      );

      expect(contact.hasMatchingAddress('+15553334444'), isTrue);
      expect(contact.hasMatchingAddress('+1 555.333.4444'), isTrue);
      expect(contact.hasMatchingAddress('  alex.smith@example.com '), isTrue);
      expect(contact.hasMatchingAddress('+15559999999'), isFalse);
      expect(contact.hasMatchingAddress('other@example.com'), isFalse);
    });

    test('ContactPhone and ContactEmail round-trip toMap / fromMap, copyWith, and equality', () {
      const phone = ContactPhone(number: '+15551234567', label: 'mobile');
      final decodedPhone = ContactPhone.fromMap(phone.toMap());
      expect(decodedPhone, equals(phone));
      expect(decodedPhone.hashCode, equals(phone.hashCode));
      expect(phone.copyWith(label: 'work'), equals(const ContactPhone(number: '+15551234567', label: 'work')));
      expect(ContactPhone.fromMap(const {}), equals(const ContactPhone(number: '', label: '')));

      const email = ContactEmail(address: 'dev@bluebubbles.app', label: 'work');
      final decodedEmail = ContactEmail.fromMap(email.toMap());
      expect(decodedEmail, equals(email));
      expect(decodedEmail.hashCode, equals(email.hashCode));
      expect(
        email.copyWith(address: 'hi@bluebubbles.app'),
        equals(const ContactEmail(address: 'hi@bluebubbles.app', label: 'work')),
      );
      expect(ContactEmail.fromMap(const {}), equals(const ContactEmail(address: '', label: '')));
    });
  });

  group('CustomGroup', () {
    test('toMap / fromMap round-trip preserves fields, defaults, and hydrated chats', () {
      final original = CustomGroup(
        id: 4,
        name: 'Family',
        sortOrder: 2,
        showUnreadBadge: false,
        chatIds: [11, 22, 33],
      );

      final map = original.toMap();
      final restored = CustomGroup.fromMap(map);

      expect(restored, equals(original));
      expect(restored.hashCode, equals(original.hashCode));
      expect(restored.id, 4);
      expect(restored.name, 'Family');
      expect(restored.sortOrder, 2);
      expect(restored.showUnreadBadge, isFalse);
      expect(restored.chatIds, [11, 22, 33]);

      final withDefaultsAndChats = CustomGroup.fromMap({
        'name': 'Work',
        'chats': [
          {'ROWID': 100, 'guid': 'iMessage;+;work-chat', 'displayName': 'Team'},
        ],
      });
      expect(withDefaultsAndChats.id, isNull);
      expect(withDefaultsAndChats.sortOrder, 0);
      expect(withDefaultsAndChats.showUnreadBadge, isTrue);
      expect(withDefaultsAndChats.chatIds, isEmpty);
      expect(withDefaultsAndChats.chats.single.guid, 'iMessage;+;work-chat');
    });

    test('copyWith updates fields and defensively copies chatIds and chats', () {
      final original = CustomGroup(
        id: 1,
        name: 'Friends',
        sortOrder: 0,
        showUnreadBadge: true,
        chatIds: [1, 2],
        chats: [Chat(id: 1, guid: 'iMessage;-;a')],
      );

      final copy = original.copyWith(id: 2, name: 'Close Friends', sortOrder: 5, showUnreadBadge: false);
      copy.chatIds.add(3);
      copy.chats.add(Chat(id: 2, guid: 'iMessage;-;b'));

      expect(copy.id, 2);
      expect(copy.name, 'Close Friends');
      expect(copy.sortOrder, 5);
      expect(copy.showUnreadBadge, isFalse);
      expect(copy.chatIds, [1, 2, 3]);
      expect(copy.chats.length, 2);

      expect(original.id, 1);
      expect(original.name, 'Friends');
      expect(original.sortOrder, 0);
      expect(original.showUnreadBadge, isTrue);
      expect(original.chatIds, [1, 2]);
      expect(original.chats.length, 1);
    });

    test('chatIds defaults to empty list and participates in equality and hashCode', () {
      final emptyGroup = CustomGroup(name: 'Empty');
      expect(emptyGroup.chatIds, isEmpty);

      final a = CustomGroup(id: 1, name: 'VIP', chatIds: [5, 6]);
      final b = CustomGroup(id: 1, name: 'VIP', chatIds: [5, 6]);
      final c = CustomGroup(id: 1, name: 'VIP', chatIds: [5, 7]);

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });
}
