import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/utils/string_utils.dart';
import 'package:collection/collection.dart';
import 'package:get/get_utils/src/extensions/string_extensions.dart';

class ChatCreatorUtils {
  static const List<int> _phoneMatchLengths = <int>[15, 14, 13, 12, 11, 10, 9, 8, 7];

  static List<ContactV2> filterContacts(List<ContactV2> contacts, String query) {
    final q = query.toLowerCase();
    final numericQ = cleansePhoneNumber(q);
    return contacts
        .where((e) =>
            e.computedDisplayName.toLowerCase().contains(q) ||
            (e.nickname?.toLowerCase().contains(q) ?? false) ||
            e.phoneNumbers.firstWhereOrNull((p) {
                  final cleaned = cleansePhoneNumber(p.number.toLowerCase());
                  return cleaned.contains(q) || (numericQ.isNotEmpty && cleaned.contains(numericQ));
                }) !=
                null ||
            e.emailAddresses.firstWhereOrNull((email) => email.address.toLowerCase().contains(q)) != null)
        .toList();
  }

  static List<Chat> filterChats(List<Chat> chats, String query, ChatServiceType selectedService) {
    if (selectedService == ChatServiceType.rcs) return const [];
    final q = query.toLowerCase();
    return chats
        .where(
          (chat) =>
              (selectedService.isIMessageService == chat.isIMessage) &&
              (chat.getTitle().toLowerCase().contains(q) ||
                  chat.handles.firstWhereOrNull((handle) =>
                          handle.address.toLowerCase().contains(q) ||
                          handle.displayName.toLowerCase().contains(q)) !=
                      null),
        )
        .toList();
  }

  static bool chatMatchesSelectedContacts(Chat chat, List<String> selectedAddresses) {
    final people = chat.people;
    if (people.length != selectedAddresses.length) return false;

    final matchedIndices = <int>{};
    for (final address in selectedAddresses) {
      int? matchedIndex;
      for (int i = 0; i < people.length; i++) {
        if (matchedIndices.contains(i)) continue;
        if (addressesMatch(address, people[i].address)) {
          matchedIndex = i;
          break;
        }
      }
      if (matchedIndex == null) return false;
      matchedIndices.add(matchedIndex);
    }

    return matchedIndices.length == selectedAddresses.length;
  }

  /// Compares two handle addresses (phone numbers or emails), tolerating
  /// differing phone number formats (country code, punctuation, etc).
  static bool addressesMatch(String a, String b) {
    final trimmedA = a.trim();
    final trimmedB = b.trim();
    if (trimmedA.isEmpty || trimmedB.isEmpty) return false;

    final aIsEmail = trimmedA.isEmail;
    final bIsEmail = trimmedB.isEmail;
    if (aIsEmail || bIsEmail) {
      return aIsEmail && bIsEmail && trimmedA.toLowerCase() == trimmedB.toLowerCase();
    }

    if (trimmedA == trimmedB) return true;

    final numA = trimmedA.numericOnly();
    final numB = trimmedB.numericOnly();
    if (numA.isEmpty || numB.isEmpty) return false;
    if (numA == numB) return true;

    final shorter = numA.length <= numB.length ? numA : numB;
    final longer = numA.length <= numB.length ? numB : numA;
    return _phoneMatchLengths.contains(shorter.length) && longer.endsWith(shorter);
  }
}
