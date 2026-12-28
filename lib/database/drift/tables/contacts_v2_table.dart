import 'package:drift/drift.dart';

/// Drift table definition for v2 contacts (`contacts_v2`).
@DataClassName('ContactV2Row')
class ContactsV2Table extends Table {
  @override
  String get tableName => 'contacts_v2';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get nativeContactId => text().unique()();
  TextColumn get displayName => text()();
  TextColumn get avatarPath => text().nullable()();
  TextColumn get addressesJson => text().withDefault(const Constant('[]'))();
  BoolColumn get isNative => boolean().withDefault(const Constant(false))();
  TextColumn get nickname => text().nullable()();
  TextColumn get firstName => text().nullable()();
  TextColumn get lastName => text().nullable()();
  TextColumn get middleName => text().nullable()();
  TextColumn get namePrefix => text().nullable()();
  TextColumn get nameSuffix => text().nullable()();
  TextColumn get company => text().nullable()();
  TextColumn get phoneNumbersJson => text().nullable()();
  TextColumn get emailAddressesJson => text().nullable()();
}
