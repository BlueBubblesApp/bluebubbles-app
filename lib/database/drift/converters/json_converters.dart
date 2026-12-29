import 'dart:convert';

import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/global/attributed_body.dart';
import 'package:bluebubbles/database/global/message_summary_info.dart';
import 'package:bluebubbles/database/global/payload_data.dart';

/// Converts nullable epoch milliseconds to a local [DateTime].
DateTime? epochMillisToDateTime(int? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);

/// Converts a nullable [DateTime] to epoch milliseconds.
int? dateTimeToEpochMillis(DateTime? dt) => dt?.millisecondsSinceEpoch;

/// Decodes a JSON array of strings defensively, returning an empty list on null or malformed input.
List<String> decodeStringList(String? json) {
  if (json == null || json.isEmpty) return [];
  try {
    final decoded = jsonDecode(json);
    if (decoded is! List) return [];
    return [
      for (final item in decoded)
        if (item is String) item,
    ];
  } catch (_) {
    return [];
  }
}

/// Encodes a list of strings to a JSON array string.
String encodeStringList(List<String> list) => jsonEncode(list);

/// Decodes a JSON object into a `Map<String, dynamic>`, returning `null` on null, empty, or malformed input.
Map<String, dynamic>? decodeJsonMap(String? json) {
  if (json == null || json.isEmpty) return null;
  try {
    final decoded = jsonDecode(json);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return null;
  } catch (_) {
    return null;
  }
}

/// Encodes a nullable JSON map to a string, returning `null` when [map] is `null`.
String? encodeJsonMap(Map<String, dynamic>? map) => map == null ? null : jsonEncode(map);

/// Decodes a JSON array of [AttributedBody] entries defensively.
List<AttributedBody> decodeAttributedBodies(String? json) {
  if (json == null || json.isEmpty) return [];
  try {
    final decoded = jsonDecode(json);
    if (decoded is! List) return [];
    final results = <AttributedBody>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      try {
        results.add(AttributedBody.fromMap(Map<String, dynamic>.from(item)));
      } catch (_) {}
    }
    return results;
  } catch (_) {
    return [];
  }
}

/// Encodes a list of [AttributedBody] entries to JSON, or `null` when empty.
String? encodeAttributedBodies(List<AttributedBody> list) =>
    list.isEmpty ? null : jsonEncode(list.map((e) => e.toMap()).toList());

/// Decodes a JSON array of [MessageSummaryInfo] entries defensively.
List<MessageSummaryInfo> decodeMessageSummaryInfos(String? json) {
  if (json == null || json.isEmpty) return [];
  try {
    final decoded = jsonDecode(json);
    if (decoded is! List) return [];
    final results = <MessageSummaryInfo>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      try {
        results.add(MessageSummaryInfo.fromJson(Map<String, dynamic>.from(item)));
      } catch (_) {}
    }
    return results;
  } catch (_) {
    return [];
  }
}

/// Encodes a list of [MessageSummaryInfo] entries to JSON, or `null` when empty.
String? encodeMessageSummaryInfos(List<MessageSummaryInfo> list) =>
    list.isEmpty ? null : jsonEncode(list.map((e) => e.toJson()).toList());

/// Decodes a JSON-serialized [PayloadData] defensively, returning `null` on null or malformed input.
PayloadData? decodePayloadData(String? json) {
  if (json == null || json.isEmpty) return null;
  try {
    final decoded = jsonDecode(json);
    if (decoded is Map) {
      return PayloadData.fromJson(Map<String, dynamic>.from(decoded));
    }
    if (decoded is List && decoded.isNotEmpty) {
      return PayloadData.fromJson(decoded);
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// Encodes a nullable [PayloadData] to JSON, returning `null` when [data] is `null`.
String? encodePayloadData(PayloadData? data) => data == null ? null : jsonEncode(data.toJson());

/// Decodes a JSON array of [ContactPhone] entries defensively.
List<ContactPhone> decodeContactPhones(String? json) {
  if (json == null || json.isEmpty) return [];
  try {
    final decoded = jsonDecode(json);
    if (decoded is! List) return [];
    final results = <ContactPhone>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      try {
        results.add(ContactPhone.fromMap(Map<String, dynamic>.from(item)));
      } catch (_) {}
    }
    return results;
  } catch (_) {
    return [];
  }
}

/// Encodes a list of [ContactPhone] entries to JSON, or `null` when empty.
String? encodeContactPhones(List<ContactPhone> list) =>
    list.isEmpty ? null : jsonEncode(list.map((e) => e.toMap()).toList());

/// Decodes a JSON array of [ContactEmail] entries defensively.
List<ContactEmail> decodeContactEmails(String? json) {
  if (json == null || json.isEmpty) return [];
  try {
    final decoded = jsonDecode(json);
    if (decoded is! List) return [];
    final results = <ContactEmail>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      try {
        results.add(ContactEmail.fromMap(Map<String, dynamic>.from(item)));
      } catch (_) {}
    }
    return results;
  } catch (_) {
    return [];
  }
}

/// Encodes a list of [ContactEmail] entries to JSON, or `null` when empty.
String? encodeContactEmails(List<ContactEmail> list) =>
    list.isEmpty ? null : jsonEncode(list.map((e) => e.toMap()).toList());
