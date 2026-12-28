import 'package:objectbox/objectbox.dart';

import 'contact_v2.dart';

/// Legacy ObjectBox entity struct used solely by `lib/generated/objectbox.g.dart`
/// for native ObjectBox → Drift migration and baseline benchmarks.
@Entity()
class Handle {
  int? id;
  int? originalROWID;

  @Unique()
  String uniqueAddressAndService;

  String address;
  String? formattedAddress;
  String service;
  String? country;
  String? defaultEmail;
  String? defaultPhone;
  String? color;

  @Backlink('handles')
  final contactsV2 = ToMany<ContactV2>();

  Handle({
    this.id,
    this.originalROWID,
    this.address = "",
    this.formattedAddress,
    this.service = 'iMessage',
    this.uniqueAddressAndService = "",
    this.country,
    this.color,
    this.defaultEmail,
    this.defaultPhone,
  }) {
    if (service.isEmpty) {
      service = 'iMessage';
    }
    if (uniqueAddressAndService.isEmpty) {
      uniqueAddressAndService = "$address/$service";
    }
  }
}
