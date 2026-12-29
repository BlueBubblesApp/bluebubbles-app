import 'package:bluebubbles/database/drift/app_database.dart';
import 'package:bluebubbles/database/drift/converters/json_converters.dart';
import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/theme_entity.dart';
import 'package:drift/drift.dart';

/// Maps a Drift [HandleRow] into a pure [Handle] domain entity.
Handle handleFromRow(HandleRow row, {List<ContactV2>? contacts}) => Handle(
  id: row.id,
  originalROWID: row.originalRowid,
  uniqueAddressAndService: row.uniqueAddressAndService,
  address: row.address,
  formattedAddress: row.formattedAddress,
  service: row.service,
  country: row.country,
  defaultEmail: row.defaultEmail,
  defaultPhone: row.defaultPhone,
  color: row.color,
  contacts: contacts,
);

/// Maps a pure [Handle] domain entity into a Drift [HandlesTableCompanion].
///
/// When [includeId] is `false` (default), the primary key is omitted so SQLite
/// auto-increments on insert and preserves existing IDs on conflict updates.
HandlesTableCompanion handleToCompanion(Handle handle, {bool includeId = false}) {
  final service = handle.service.isEmpty ? 'iMessage' : handle.service;
  final uniqueKey = handle.uniqueAddressAndService.isEmpty
      ? '${handle.address}/$service'
      : handle.uniqueAddressAndService;
  return HandlesTableCompanion(
    id: includeId && handle.id != null && handle.id! > 0 ? Value(handle.id!) : const Value.absent(),
    originalRowid: Value(handle.originalROWID),
    uniqueAddressAndService: Value(uniqueKey),
    address: Value(handle.address),
    formattedAddress: Value(handle.formattedAddress),
    service: Value(service),
    country: Value(handle.country),
    defaultEmail: Value(handle.defaultEmail),
    defaultPhone: Value(handle.defaultPhone),
    color: Value(handle.color),
  );
}

/// Maps a Drift [ContactV2Row] into a pure [ContactV2] domain entity.
ContactV2 contactV2FromRow(ContactV2Row row, {List<int>? handleIds, List<Handle>? handles}) => ContactV2(
  id: row.id,
  nativeContactId: row.nativeContactId,
  displayName: row.displayName,
  avatarPath: row.avatarPath,
  addresses: decodeStringList(row.addressesJson),
  isNative: row.isNative,
  nickname: row.nickname,
  firstName: row.firstName,
  lastName: row.lastName,
  middleName: row.middleName,
  namePrefix: row.namePrefix,
  nameSuffix: row.nameSuffix,
  company: row.company,
  phoneNumbers: decodeContactPhones(row.phoneNumbersJson),
  emailAddresses: decodeContactEmails(row.emailAddressesJson),
  handleIds: handleIds,
  handles: handles,
);

/// Maps a pure [ContactV2] domain entity into a Drift [ContactsV2TableCompanion].
ContactsV2TableCompanion contactV2ToCompanion(ContactV2 contact, {bool includeId = false}) => ContactsV2TableCompanion(
  id: includeId && contact.id > 0 ? Value(contact.id) : const Value.absent(),
  nativeContactId: Value(contact.nativeContactId),
  displayName: Value(contact.displayName),
  avatarPath: Value(contact.avatarPath),
  addressesJson: Value(encodeStringList(contact.addresses)),
  isNative: Value(contact.isNative),
  nickname: Value(contact.nickname),
  firstName: Value(contact.firstName),
  lastName: Value(contact.lastName),
  middleName: Value(contact.middleName),
  namePrefix: Value(contact.namePrefix),
  nameSuffix: Value(contact.nameSuffix),
  company: Value(contact.company),
  phoneNumbersJson: Value(encodeContactPhones(contact.phoneNumbers)),
  emailAddressesJson: Value(encodeContactEmails(contact.emailAddresses)),
);

/// Maps a Drift [CustomGroupRow] into a pure [CustomGroup] domain entity.
CustomGroup customGroupFromRow(CustomGroupRow row, {List<int>? chatIds}) => CustomGroup(
  id: row.id,
  name: row.name,
  sortOrder: row.sortOrder,
  showUnreadBadge: row.showUnreadBadge,
  chatIds: chatIds,
);

/// Maps a pure [CustomGroup] domain entity into a Drift [CustomGroupsTableCompanion].
CustomGroupsTableCompanion customGroupToCompanion(CustomGroup group, {bool includeId = false}) =>
    CustomGroupsTableCompanion(
      id: includeId && group.id != null && group.id! > 0 ? Value(group.id!) : const Value.absent(),
      name: Value(group.name),
      sortOrder: Value(group.sortOrder),
      showUnreadBadge: Value(group.showUnreadBadge),
    );

/// Maps a Drift [ThemeRow] into a pure [ThemeStruct] domain entity.
///
/// Falls back to [ThemeStruct.defaultLightThemeData] if persisted JSON is malformed.
ThemeStruct themeFromRow(ThemeRow row) {
  var themeData = ThemeStruct.defaultLightThemeData;
  try {
    themeData = ThemeStruct.themeDataFromJson(row.themeDataJson);
  } catch (_) {}
  return ThemeStruct(
    id: row.id,
    name: row.name,
    gradientBg: row.gradientBg,
    googleFont: row.googleFont,
    themeData: themeData,
  );
}

/// Maps a pure [ThemeStruct] domain entity into a Drift [ThemesTableCompanion].
ThemesTableCompanion themeToCompanion(ThemeStruct theme, {bool includeId = false}) => ThemesTableCompanion(
  id: includeId && theme.id != null && theme.id! > 0 ? Value(theme.id!) : const Value.absent(),
  name: Value(theme.name),
  gradientBg: Value(theme.gradientBg),
  googleFont: Value(theme.googleFont),
  themeDataJson: Value(theme.dbThemeData),
);

/// Maps a Drift [FcmDataRow] into a pure [FCMData] domain entity.
FCMData fcmDataFromRow(FcmDataRow row) => FCMData(
  id: row.id,
  projectID: row.projectId,
  storageBucket: row.storageBucket,
  apiKey: row.apiKey,
  firebaseURL: row.firebaseUrl,
  clientID: row.clientId,
  applicationID: row.applicationId,
);

/// Maps a pure [FCMData] domain entity into a Drift [FcmDataTableCompanion].
FcmDataTableCompanion fcmDataToCompanion(FCMData data, {bool includeId = false}) => FcmDataTableCompanion(
  id: includeId && data.id != null && data.id! > 0 ? Value(data.id!) : const Value.absent(),
  projectId: Value(data.projectID),
  storageBucket: Value(data.storageBucket),
  apiKey: Value(data.apiKey),
  firebaseUrl: Value(data.firebaseURL),
  clientId: Value(data.clientID),
  applicationId: Value(data.applicationID),
);
