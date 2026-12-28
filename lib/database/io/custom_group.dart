import 'package:objectbox/objectbox.dart';

import 'chat.dart';

/// Legacy ObjectBox entity struct used solely by `lib/generated/objectbox.g.dart`
/// for native ObjectBox → Drift migration and baseline benchmarks.
@Entity()
class CustomGroup {
  int? id;

  @Index(type: IndexType.value)
  @Unique()
  String name;

  int sortOrder;
  bool showUnreadBadge;

  final chats = ToMany<Chat>();

  CustomGroup({
    this.id,
    required this.name,
    this.sortOrder = 0,
    this.showUnreadBadge = true,
  });
}
