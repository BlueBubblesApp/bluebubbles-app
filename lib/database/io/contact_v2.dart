import 'dart:convert';

import 'package:objectbox/objectbox.dart';

import 'handle.dart';

/// A phone number with an associated label (e.g., "mobile", "work", "home").
class ContactPhone {
  final String number;
  final String label;

  const ContactPhone({required this.number, required this.label});

  Map<String, dynamic> toMap() => {'number': number, 'label': label};

  static ContactPhone fromMap(Map<String, dynamic> m) =>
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

  Map<String, dynamic> toMap() => {'address': address, 'label': label};

  static ContactEmail fromMap(Map<String, dynamic> m) =>
      ContactEmail(address: m['address'] ?? '', label: m['label'] ?? '');

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is ContactEmail && address == other.address && label == other.label);

  @override
  int get hashCode => Object.hash(address, label);
}

/// Legacy ObjectBox entity struct used solely by `lib/generated/objectbox.g.dart`
/// for native ObjectBox → Drift migration and baseline benchmarks.
@Entity()
class ContactV2 {
  ContactV2({
    this.id = 0,
    required this.displayName,
    required this.nativeContactId,
    this.isNative = false,
    this.avatarPath,
    this.addresses = const [],
    this.nickname,
    this.firstName,
    this.lastName,
    this.middleName,
    this.namePrefix,
    this.nameSuffix,
    this.company,
  });

  @Id()
  int id;

  String displayName;

  @Index()
  @Unique()
  String nativeContactId;

  String? avatarPath;
  List<String> addresses;

  String? nickname;
  String? firstName;
  String? lastName;
  String? middleName;
  String? namePrefix;
  String? nameSuffix;
  String? company;
  bool isNative = false;

  @Transient()
  List<ContactPhone> phoneNumbers = [];

  String? get dbPhoneNumbers => phoneNumbers.isEmpty ? null : jsonEncode(phoneNumbers.map((e) => e.toMap()).toList());

  set dbPhoneNumbers(String? json) {
    phoneNumbers = json == null
        ? []
        : (jsonDecode(json) as List).map((e) => ContactPhone.fromMap(e as Map<String, dynamic>)).toList();
  }

  @Transient()
  List<ContactEmail> emailAddresses = [];

  String? get dbEmailAddresses =>
      emailAddresses.isEmpty ? null : jsonEncode(emailAddresses.map((e) => e.toMap()).toList());

  set dbEmailAddresses(String? json) {
    emailAddresses = json == null
        ? []
        : (jsonDecode(json) as List).map((e) => ContactEmail.fromMap(e as Map<String, dynamic>)).toList();
  }

  final handles = ToMany<Handle>();
}
