import 'package:collection/collection.dart';
import 'package:dlibphonenumber/dlibphonenumber.dart';

import 'contact_v2_entity.dart';

class Handle {
  int? id;
  int? originalROWID;
  String uniqueAddressAndService;
  String address;
  String? formattedAddress;
  String service;
  String? country;
  String? defaultEmail;
  String? defaultPhone;
  String? color;

  /// Linked contacts for this handle (hydrated from the contact-handle join table).
  List<ContactV2> contacts;

  Handle({
    this.id,
    this.originalROWID,
    this.address = '',
    this.formattedAddress,
    this.service = 'iMessage',
    this.uniqueAddressAndService = '',
    this.country,
    this.color,
    this.defaultEmail,
    this.defaultPhone,
    List<ContactV2>? contacts,
  }) : contacts = contacts ?? [] {
    if (service.isEmpty) {
      service = 'iMessage';
    }
    if (uniqueAddressAndService.isEmpty) {
      uniqueAddressAndService = '$address/$service';
    }
  }

  String get displayName {
    if (address.startsWith('urn:biz')) return 'Business';
    if (contacts.isNotEmpty) {
      // Prioritize native contacts, but fall back to any contact if no native ones exist (should be rare)
      final firstNativeContact = contacts.where((c) => c.isNative).firstOrNull;
      final nativeNickname = firstNativeContact?.nickname;
      if (!_isNullOrEmpty(nativeNickname)) return nativeNickname!;

      final nativeDisplayName = firstNativeContact?.displayName;
      if (!_isNullOrEmpty(nativeDisplayName)) return nativeDisplayName!;

      // The server can send a person twice, only one with a nickname
      final nickname = contacts.map((c) => c.nickname).nonNulls.where((n) => n.isNotEmpty).firstOrNull;
      if (nickname != null) return nickname;

      final computedDisplayName = contacts.first.computedDisplayName;
      if (!_isNullOrEmpty(computedDisplayName)) return computedDisplayName;
    }

    // Formatted address should be filled out by sync. If it's missing,
    // format on demand so UI callers still get a readable phone number.
    return address.contains('@') ? address : (formattedAddress ?? _formatPhoneNumber(address, country: country));
  }

  String get reactionDisplayName {
    if (address.startsWith('urn:biz')) return 'Business';
    if (contacts.isNotEmpty) {
      // The first linked contact's nickname or first name. On Android that's normally the one address book entry; on
      // desktop the server can send a person twice (the Mac's card and an Android upload), only one with a first name
      for (final contact in contacts) {
        final shortName = _isNullOrEmpty(contact.nickname) ? contact.firstName : contact.nickname;
        if (!_isNullOrEmpty(shortName)) return shortName!;
      }

      final computedDisplayName = contacts.first.computedDisplayName;
      if (!_isNullOrEmpty(computedDisplayName)) return computedDisplayName;
    }

    // For reactions, we want to show the formatted address for phone numbers, but the regular address for emails
    return address.contains('@') ? address : (formattedAddress ?? address);
  }

  String get shortName {
    if (contacts.isEmpty) return reactionDisplayName;
    final name = reactionDisplayName;
    final spaceIdx = name.indexOf(' ');
    return spaceIdx == -1 ? name : name.substring(0, spaceIdx);
  }

  String? get initials {
    if (address.startsWith('urn:biz')) return null;

    // Check ContactV2 first for initials
    if (contacts.isNotEmpty) {
      final contactInitials = contacts.first.initials;
      if (contactInitials != null) return contactInitials;
    }

    // Split by space/dash/underscore and take first alpha of first + last word
    final parts = displayName.trim().split(RegExp(r'[ \-_]'));
    if (parts.length == 1) return _firstAlpha(parts[0])?.toUpperCase();

    final firstPart = (_firstAlpha(parts.first) ?? '').toUpperCase();
    final lastPart = (_firstAlpha(parts.last) ?? '').toUpperCase();

    return (firstPart + lastPart).isEmpty ? null : firstPart + lastPart;
  }

  /// Formats and sets [formattedAddress] if not already set.
  ///
  /// For emails and business chats (urn:biz), uses [address] as-is.
  /// For phone numbers, formats them internationally using [country] (defaulting to US).
  Future<void> updateFormattedAddress() async {
    if (!_isNullOrEmpty(formattedAddress)) return;

    if (address.contains('@') || address.startsWith('urn:biz')) {
      formattedAddress = address;
    } else {
      formattedAddress = _formatPhoneNumber(address, country: country);
    }
  }

  static Handle merge(Handle handle1, Handle handle2) {
    handle1.id ??= handle2.id;
    handle1.originalROWID ??= handle2.originalROWID;
    handle1.color ??= handle2.color;
    handle1.country ??= handle2.country;
    handle1.formattedAddress ??= handle2.formattedAddress;
    if (_isNullOrEmpty(handle1.defaultPhone)) {
      handle1.defaultPhone = handle2.defaultPhone;
    }
    if (_isNullOrEmpty(handle1.defaultEmail)) {
      handle1.defaultEmail = handle2.defaultEmail;
    }

    return handle1;
  }

  factory Handle.fromMap(Map<String, dynamic> json) => Handle(
    id: json['ROWID'] ?? json['id'],
    // Server participants payloads carry the sender ROWID under "ROWID" and
    // omit "originalROWID". Falling back preserves that ROWID as the
    // originalROWID so Message.handleId → Handle lookups succeed for
    // brand-new chats synced via bulkSyncChats.
    originalROWID: json['originalROWID'] ?? json['ROWID'],
    address: json['address'] ?? '',
    formattedAddress: json['formattedAddress'],
    service: json['service'] ?? 'iMessage',
    uniqueAddressAndService:
        json['uniqueAddrAndService'] ?? "${json['address'] ?? ''}/${json['service'] ?? 'iMessage'}",
    country: json['country'],
    color: json['color'],
    defaultPhone: json['defaultPhone'],
    defaultEmail: json['defaultEmail'],
    contacts: (json['contacts'] as List?)?.map((e) => ContactV2.fromMap(Map<String, dynamic>.from(e as Map))).toList(),
  );

  Map<String, dynamic> toMap() {
    return {
      'ROWID': id,
      'originalROWID': originalROWID,
      'address': address,
      'formattedAddress': formattedAddress,
      'service': service,
      'uniqueAddrAndService': uniqueAddressAndService,
      'country': country,
      'color': color,
      'defaultPhone': defaultPhone,
      'defaultEmail': defaultEmail,
    };
  }

  Handle copyWith({
    int? id,
    int? originalROWID,
    String? uniqueAddressAndService,
    String? address,
    String? formattedAddress,
    String? service,
    String? country,
    String? defaultEmail,
    String? defaultPhone,
    String? color,
    List<ContactV2>? contacts,
  }) {
    final nextAddress = address ?? this.address;
    final nextService = service ?? this.service;
    final nextUnique =
        uniqueAddressAndService ??
        ((address != null || service != null) ? '$nextAddress/$nextService' : this.uniqueAddressAndService);
    return Handle(
      id: id ?? this.id,
      originalROWID: originalROWID ?? this.originalROWID,
      uniqueAddressAndService: nextUnique,
      address: nextAddress,
      formattedAddress: formattedAddress ?? this.formattedAddress,
      service: nextService,
      country: country ?? this.country,
      defaultEmail: defaultEmail ?? this.defaultEmail,
      defaultPhone: defaultPhone ?? this.defaultPhone,
      color: color ?? this.color,
      contacts: contacts ?? List<ContactV2>.of(this.contacts),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Handle &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          originalROWID == other.originalROWID &&
          uniqueAddressAndService == other.uniqueAddressAndService &&
          address == other.address &&
          formattedAddress == other.formattedAddress &&
          service == other.service &&
          country == other.country &&
          defaultEmail == other.defaultEmail &&
          defaultPhone == other.defaultPhone &&
          color == other.color);

  @override
  int get hashCode => Object.hash(
    id,
    originalROWID,
    uniqueAddressAndService,
    address,
    formattedAddress,
    service,
    country,
    defaultEmail,
    defaultPhone,
    color,
  );
}

bool _isNullOrEmpty(String? value) => value == null || value.trim().isEmpty;

String? _firstAlpha(String? value) {
  if (value == null) return null;
  for (int i = 0; i < value.length; i++) {
    final c = value.codeUnitAt(i);
    if ((c >= 65 && c <= 90) || (c >= 97 && c <= 122)) {
      return String.fromCharCode(c & ~0x20);
    }
  }
  return null;
}

String _formatPhoneNumber(String raw, {String? country}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.contains('@') || trimmed.contains('urn:biz')) {
    return raw;
  }

  try {
    final cc = (country != null && country.isNotEmpty) ? country : 'US';
    final parsed = PhoneNumberUtil.instance.parse(trimmed, trimmed.startsWith('+') ? null : cc);
    return PhoneNumberUtil.instance.format(parsed, PhoneNumberFormat.international);
  } catch (_) {
    return raw;
  }
}
