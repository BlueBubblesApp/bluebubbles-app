import 'package:collection/collection.dart';

import 'chat_entity.dart';

class CustomGroup {
  int? id;

  String name;

  /// Manual ordering for display in the settings list (lowest first).
  int sortOrder;

  /// Whether the conversation list's custom group filter chip shows an
  /// unread-count badge for this group. Defaults to on to match the
  /// pre-existing (unconditional) badge behavior.
  bool showUnreadBadge;

  /// Foreign key IDs of chats belonging to this custom group.
  List<int> chatIds;

  /// Hydrated chats belonging to this custom group.
  List<Chat> chats;

  CustomGroup({
    this.id,
    required this.name,
    this.sortOrder = 0,
    this.showUnreadBadge = true,
    List<int>? chatIds,
    List<Chat>? chats,
  }) : chatIds = chatIds ?? [],
       chats = chats ?? [];

  factory CustomGroup.fromMap(Map<String, dynamic> json) => CustomGroup(
    id: json['id'] as int?,
    name: json['name'] as String,
    sortOrder: json['sortOrder'] as int? ?? 0,
    showUnreadBadge: json['showUnreadBadge'] as bool? ?? true,
    chatIds: (json['chatIds'] as List?)?.map((e) => e as int).toList(),
    chats: (json['chats'] as List?)?.map((e) => Chat.fromMap(Map<String, dynamic>.from(e as Map))).toList(),
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'sortOrder': sortOrder,
    'showUnreadBadge': showUnreadBadge,
    'chatIds': chatIds,
  };

  CustomGroup copyWith({
    int? id,
    String? name,
    int? sortOrder,
    bool? showUnreadBadge,
    List<int>? chatIds,
    List<Chat>? chats,
  }) => CustomGroup(
    id: id ?? this.id,
    name: name ?? this.name,
    sortOrder: sortOrder ?? this.sortOrder,
    showUnreadBadge: showUnreadBadge ?? this.showUnreadBadge,
    chatIds: chatIds ?? List<int>.of(this.chatIds),
    chats: chats ?? List<Chat>.of(this.chats),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomGroup &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          sortOrder == other.sortOrder &&
          showUnreadBadge == other.showUnreadBadge &&
          const ListEquality<int>().equals(chatIds, other.chatIds));

  @override
  int get hashCode => Object.hash(id, name, sortOrder, showUnreadBadge, Object.hashAll(chatIds));
}
