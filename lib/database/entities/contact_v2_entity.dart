import 'dart:convert';

import 'package:collection/collection.dart';

import 'handle_entity.dart';

/// A phone number with an associated label (e.g., "mobile", "work", "home").
class ContactPhone {
  final String number;
  final String label;

  const ContactPhone({required this.number, required this.label});

  ContactPhone copyWith({String? number, String? label}) =>
      ContactPhone(number: number ?? this.number, label: label ?? this.label);

  Map<String, dynamic> toMap() => {'number': number, 'label': label};

  factory ContactPhone.fromMap(Map<String, dynamic> m) =>
      ContactPhone(number: m['number'] ?? '', label: m['label'] ?? '');

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is ContactPhone && number == other.number && label == other.label);

  @override
  int get hashCode => Object.hash(number, label);
}

/// An email address with an associated label (e.g., "work", "home").
class ContactEmail {
  final String address;
  final String label;

  const ContactEmail({required this.address, required this.label});

  ContactEmail copyWith({String? address, String? label}) =>
      ContactEmail(address: address ?? this.address, label: label ?? this.label);

  Map<String, dynamic> toMap() => {'address': address, 'label': label};

  factory ContactEmail.fromMap(Map<String, dynamic> m) =>
      ContactEmail(address: m['address'] ?? '', label: m['label'] ?? '');

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is ContactEmail && address == other.address && label == other.label);

  @override
  int get hashCode => Object.hash(address, label);
}

/// ContactV2 - Contact entity supporting N:M relationship with [Handle]s.
class ContactV2 {
  int id;

  /// Display name of the contact.
  String displayName;

  /// Contact ID. May be "native", or not, depending on if it
  /// originated from the device's native contact store or was created on the server.
  String nativeContactId;

  /// Local file path to the avatar image (if any).
  String? avatarPath;

  /// Normalized list of phone numbers and emails.
  /// Phone numbers should be stripped of non-digits; emails should be lowercased.
  List<String> addresses;

  // --- Structured name fields ---
  String? nickname;
  String? firstName;
  String? lastName;
  String? middleName;
  String? namePrefix;
  String? nameSuffix;

  /// Company / organization name.
  String? company;

  /// Whether this contact originated from the device's native contact store
  /// (flutter_contacts). False for contacts synced from the BlueBubbles server.
  bool isNative;

  /// Labeled phone numbers.
  List<ContactPhone> phoneNumbers;

  /// Labeled email addresses.
  List<ContactEmail> emailAddresses;

  /// Foreign key IDs of linked [Handle]s.
  List<int> handleIds;

  /// Hydrated linked [Handle]s.
  List<Handle> handles;

  ContactV2({
    this.id = 0,
    required this.displayName,
    required this.nativeContactId,
    this.isNative = false,
    this.avatarPath,
    List<String>? addresses,
    this.nickname,
    this.firstName,
    this.lastName,
    this.middleName,
    this.namePrefix,
    this.nameSuffix,
    this.company,
    List<ContactPhone>? phoneNumbers,
    List<ContactEmail>? emailAddresses,
    List<int>? handleIds,
    List<Handle>? handles,
  }) : addresses = addresses ?? [],
       phoneNumbers = phoneNumbers ?? [],
       emailAddresses = emailAddresses ?? [],
       handleIds = handleIds ?? [],
       handles = handles ?? [];

  String? get dbPhoneNumbers => phoneNumbers.isEmpty ? null : jsonEncode(phoneNumbers.map((e) => e.toMap()).toList());

  set dbPhoneNumbers(String? json) {
    phoneNumbers = json == null
        ? []
        : (jsonDecode(json) as List).map((e) => ContactPhone.fromMap(e as Map<String, dynamic>)).toList();
  }

  String? get dbEmailAddresses =>
      emailAddresses.isEmpty ? null : jsonEncode(emailAddresses.map((e) => e.toMap()).toList());

  set dbEmailAddresses(String? json) {
    emailAddresses = json == null
        ? []
        : (jsonDecode(json) as List).map((e) => ContactEmail.fromMap(e as Map<String, dynamic>)).toList();
  }

  /// Returns the best display name: prefers nickname, then first+last, then raw displayName, then company.
  String get computedDisplayName {
    final trimmedNick = nickname?.trim();
    if (trimmedNick != null && trimmedNick.isNotEmpty) return trimmedNick;
    final full = [firstName?.trim(), lastName?.trim()].where((s) => s != null && s.isNotEmpty).join(' ');
    if (full.isNotEmpty) return full;
    if (displayName.trim().isNotEmpty) return displayName;
    final trimmedCompany = company?.trim();
    if (trimmedCompany != null && trimmedCompany.isNotEmpty) return trimmedCompany;
    return displayName;
  }

  /// Get the initials from the structured name, falling back to display name / company.
  /// Only letter characters are considered; returns null if none are found.
  String? get initials {
    // Prefer structured first/last name when available
    final first = _firstAlpha(firstName);
    final last = _firstAlpha(lastName);

    if (first != null || last != null) {
      return ((first ?? '') + (last ?? '')).toUpperCase();
    }

    // Fall back to display name (or company when displayName is blank)
    final source = displayName.trim().isNotEmpty ? displayName.trim() : (company?.trim() ?? '');
    if (source.isEmpty) return null;

    final alphaParts = source
        .split(RegExp(r'\s+'))
        .map(_firstAlpha)
        .whereType<String>()
        .toList();
    if (alphaParts.isEmpty) return null;
    if (alphaParts.length == 1) return alphaParts.first.toUpperCase();

    return (alphaParts.first + alphaParts.last).toUpperCase();
  }

  /// Normalize a phone number by removing all non-digit characters (preserving leading '+').
  static String normalizePhoneNumber(String phone) {
    return phone.replaceAll(RegExp(r'[^\d+]'), '');
  }

  /// Normalize an email by converting to lowercase and trimming.
  static String normalizeEmail(String email) {
    return email.toLowerCase().trim();
  }

  /// Check if an address matches any of this contact's addresses.
  bool hasMatchingAddress(String address) {
    final normalized = address.contains('@') ? normalizeEmail(address) : normalizePhoneNumber(address);

    return addresses.any((contactAddress) {
      final contactNormalized = contactAddress.contains('@')
          ? normalizeEmail(contactAddress)
          : normalizePhoneNumber(contactAddress);
      return contactNormalized == normalized;
    });
  }

  /// Formats this contact for the server upload API.
  /// Field names match what the server expects (and sends back on fetch).
  /// [deviceId] is the phone's device ID: Android contact ids are small per-device integers, so two phones
  /// uploading to one server would otherwise claim each other's contacts.
  Map<String, dynamic> toServerMap({required String deviceId}) {
    return {
      'externalId': '$deviceId:$nativeContactId',
      'displayName': displayName,
      'firstName': firstName,
      'lastName': lastName,
      'phoneNumbers': phoneNumbers.map((e) => e.number).toList(),
      'emails': emailAddresses.map((e) => e.address).toList(),
    };
  }

  /// Convert to map for serialization.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'displayName': displayName,
      'nativeContactId': nativeContactId,
      'avatarPath': avatarPath,
      'addresses': addresses,
      'nickname': nickname,
      'firstName': firstName,
      'lastName': lastName,
      'middleName': middleName,
      'namePrefix': namePrefix,
      'nameSuffix': nameSuffix,
      'company': company,
      'isNative': isNative,
      'phoneNumbers': phoneNumbers.map((e) => e.toMap()).toList(),
      'emailAddresses': emailAddresses.map((e) => e.toMap()).toList(),
      'handleIds': handleIds,
    };
  }

  /// Create from map (deserialization).
  factory ContactV2.fromMap(Map<String, dynamic> map) {
    return ContactV2(
      id: map['id'] ?? 0,
      displayName: map['displayName'] ?? '',
      nativeContactId: map['nativeContactId'] ?? '',
      isNative: map['isNative'] ?? false,
      avatarPath: map['avatarPath'],
      addresses: List<String>.from(map['addresses'] ?? const []),
      nickname: map['nickname'],
      firstName: map['firstName'],
      lastName: map['lastName'],
      middleName: map['middleName'],
      namePrefix: map['namePrefix'],
      nameSuffix: map['nameSuffix'],
      company: map['company'],
      phoneNumbers: (map['phoneNumbers'] as List?)
          ?.map((e) => ContactPhone.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      emailAddresses: (map['emailAddresses'] as List?)
          ?.map((e) => ContactEmail.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList(),
      handleIds: (map['handleIds'] as List?)?.map((e) => e as int).toList(),
      handles: (map['handles'] as List?)?.map((e) => Handle.fromMap(Map<String, dynamic>.from(e as Map))).toList(),
    );
  }

  ContactV2 copyWith({
    int? id,
    String? displayName,
    String? nativeContactId,
    String? avatarPath,
    List<String>? addresses,
    String? nickname,
    String? firstName,
    String? lastName,
    String? middleName,
    String? namePrefix,
    String? nameSuffix,
    String? company,
    bool? isNative,
    List<ContactPhone>? phoneNumbers,
    List<ContactEmail>? emailAddresses,
    List<int>? handleIds,
    List<Handle>? handles,
  }) {
    return ContactV2(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      nativeContactId: nativeContactId ?? this.nativeContactId,
      avatarPath: avatarPath ?? this.avatarPath,
      addresses: addresses ?? List<String>.of(this.addresses),
      nickname: nickname ?? this.nickname,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      middleName: middleName ?? this.middleName,
      namePrefix: namePrefix ?? this.namePrefix,
      nameSuffix: nameSuffix ?? this.nameSuffix,
      company: company ?? this.company,
      isNative: isNative ?? this.isNative,
      phoneNumbers: phoneNumbers ?? List<ContactPhone>.of(this.phoneNumbers),
      emailAddresses: emailAddresses ?? List<ContactEmail>.of(this.emailAddresses),
      handleIds: handleIds ?? List<int>.of(this.handleIds),
      handles: handles ?? List<Handle>.of(this.handles),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ContactV2 &&
          runtimeType == other.runtimeType &&
          nativeContactId == other.nativeContactId &&
          displayName == other.displayName &&
          const ListEquality<String>().equals(addresses, other.addresses) &&
          avatarPath == other.avatarPath);

  @override
  int get hashCode => Object.hash(nativeContactId, displayName, Object.hashAll(addresses), avatarPath);
}

final RegExp _unicodeLetter = RegExp(r'\p{L}', unicode: true);

String? _firstAlpha(String? value) {
  if (value == null || value.isEmpty) return null;
  return _unicodeLetter.firstMatch(value)?.group(0)?.toUpperCase();
}
