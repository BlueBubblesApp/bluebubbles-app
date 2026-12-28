import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:collection/collection.dart';

import 'search_models.dart';

class SearchQueryHelper {
  static Future<List<SearchResultItem>> runLocal({
    required String term,
    required Chat? selectedChat,
    required Handle? selectedHandle,
    required bool isFromMe,
    required bool isNotFromMe,
    required DateTime? sinceDate,
  }) async {
    final hasExtraFilters = isFromMe || isNotFromMe || selectedHandle != null || sinceDate != null;
    final rawResults = await MessageRepo.searchMessages(
      term,
      chatId: selectedChat?.id,
      limit: hasExtraFilters ? 200 : 50,
    );

    final filtered = rawResults
        .where((m) {
          if (m.isReaction) return false;
          if (m.dateCreated == null) return false;
          if (isFromMe && m.isFromMe != true) return false;
          if (isNotFromMe && m.isFromMe != false) return false;
          if (!isFromMe && !isNotFromMe && selectedHandle != null) {
            final matchesId = selectedHandle.id != null && m.handle?.id == selectedHandle.id;
            final matchesRowId = selectedHandle.originalROWID != null && m.handleId == selectedHandle.originalROWID;
            if (!matchesId && !matchesRowId) return false;
          }
          if (sinceDate != null && m.dateCreated!.isBefore(sinceDate)) return false;
          return true;
        })
        .take(50)
        .toList();

    final guids = filtered.map((m) => m.guid).whereType<String>().toList();
    if (guids.isNotEmpty) {
      final associated = await MessageRepo.findAssociatedMessagesForGuids(guids);
      final reactions = MessageHelper.normalizedAssociatedMessages(
        associated.values.expand((list) => list).where((e) => e.dateDeleted == null && e.isReaction).toList(),
      );
      for (final m in filtered) {
        if (m.guid != null) {
          m.associatedMessages = reactions.where((e) => e.associatedMessageGuid == m.guid).toList();
        }
      }
    }

    final items = <SearchResultItem>[];
    for (final message in filtered) {
      final chat = message.chat;
      if (chat == null) continue;
      items.add(SearchResultItem(chat: chat, message: message));
    }
    return items;
  }

  static Future<List<SearchResultItem>> runNetwork({
    required String term,
    required Chat? selectedChat,
    required Handle? selectedHandle,
    required bool isFromMe,
    required bool isNotFromMe,
    required DateTime? sinceDate,
  }) async {
    final whereClause = <Map<String, dynamic>>[
      {
        'statement': 'message.text LIKE :term COLLATE NOCASE',
        'args': {'term': "%$term%"},
      },
      {'statement': 'message.associated_message_guid IS NULL', 'args': null},
    ];

    if (selectedChat != null) {
      whereClause.add({
        'statement': 'chat.guid = :guid',
        'args': {'guid': selectedChat.guid},
      });
    }

    if (isFromMe) {
      whereClause.add({
        'statement': 'message.is_from_me = :isFromMe',
        'args': {'isFromMe': 1},
      });
    } else if (isNotFromMe) {
      whereClause.add({
        'statement': 'message.is_from_me = :isFromMe',
        'args': {'isFromMe': 0},
      });
    } else if (selectedHandle != null) {
      whereClause.add({
        'statement': 'handle.id = :addr',
        'args': {'addr': selectedHandle.address},
      });
    }

    final results = await MessagesService.getMessages(
      limit: 50,
      after: sinceDate?.millisecondsSinceEpoch,
      withChats: true,
      withHandles: true,
      withAttachments: true,
      withChatParticipants: true,
      where: whereClause,
    );

    final itemChats = <Chat>[];
    final itemMessages = <Message>[];
    for (final item in results) {
      itemChats.add(Chat.fromMap(item['chats'][0]));
      itemMessages.add(Message.fromMap(item));
    }

    final chatGuids = itemChats.map((e) => e.guid).toList();
    final dbChats = await ChatRepo.findByGuids(chatGuids);

    final items = <SearchResultItem>[];
    for (int i = 0; i < itemChats.length; i++) {
      final chat = dbChats.firstWhereOrNull((e) => e.guid == itemChats[i].guid) ?? itemChats[i];
      items.add(SearchResultItem(chat: chat, message: itemMessages[i]));
    }
    return items;
  }
}
