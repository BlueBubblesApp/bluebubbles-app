import 'package:bluebubbles/database/entities/contact_v2_entity.dart';
import 'package:bluebubbles/database/entities/custom_group_entity.dart';
import 'package:bluebubbles/database/entities/fcm_data_entity.dart';
import 'package:bluebubbles/database/entities/handle_entity.dart';
import 'package:bluebubbles/database/entities/theme_entity.dart';
import 'package:bluebubbles/database/io/contact_v2.dart' as obx;
import 'package:bluebubbles/database/io/custom_group.dart' as obx;
import 'package:bluebubbles/database/io/fcm_data.dart' as obx;
import 'package:bluebubbles/database/io/handle.dart' as obx;
import 'package:bluebubbles/database/io/theme.dart' as obx;

/// Maps an ObjectBox [obx.Handle] into a pure [Handle] domain entity.
Handle handleFromObx(obx.Handle row, {List<ContactV2>? contacts}) => Handle(
  id: row.id,
  originalROWID: row.originalROWID,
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

/// Maps a pure [Handle] domain entity into an ObjectBox [obx.Handle].
obx.Handle handleToObx(Handle handle, {int? overrideId}) {
  final service = handle.service.isEmpty ? 'iMessage' : handle.service;
  final uniqueKey = handle.uniqueAddressAndService.isEmpty
      ? '${handle.address}/$service'
      : handle.uniqueAddressAndService;
  return obx.Handle(
    id: overrideId ?? ((handle.id != null && handle.id! > 0) ? handle.id : 0),
    originalROWID: handle.originalROWID,
    uniqueAddressAndService: uniqueKey,
    address: handle.address,
    formattedAddress: handle.formattedAddress,
    service: service,
    country: handle.country,
    defaultEmail: handle.defaultEmail,
    defaultPhone: handle.defaultPhone,
    color: handle.color,
  );
}

/// Maps an ObjectBox [obx.ContactV2] into a pure [ContactV2] domain entity.
ContactV2 contactV2FromObx(obx.ContactV2 row, {List<int>? handleIds, List<Handle>? handles}) => ContactV2(
  id: row.id,
  nativeContactId: row.nativeContactId,
  displayName: row.displayName,
  avatarPath: row.avatarPath,
  addresses: List<String>.of(row.addresses),
  isNative: row.isNative,
  nickname: row.nickname,
  firstName: row.firstName,
  lastName: row.lastName,
  middleName: row.middleName,
  namePrefix: row.namePrefix,
  nameSuffix: row.nameSuffix,
  company: row.company,
  phoneNumbers: [for (final p in row.phoneNumbers) ContactPhone(number: p.number, label: p.label)],
  emailAddresses: [for (final e in row.emailAddresses) ContactEmail(address: e.address, label: e.label)],
  handleIds: handleIds,
  handles: handles,
);

/// Maps a pure [ContactV2] domain entity into an ObjectBox [obx.ContactV2].
obx.ContactV2 contactV2ToObx(ContactV2 contact, {int? overrideId}) =>
    obx.ContactV2(
        id: overrideId ?? (contact.id > 0 ? contact.id : 0),
        nativeContactId: contact.nativeContactId,
        displayName: contact.displayName,
        avatarPath: contact.avatarPath,
        addresses: List<String>.of(contact.addresses),
        isNative: contact.isNative,
        nickname: contact.nickname,
        firstName: contact.firstName,
        lastName: contact.lastName,
        middleName: contact.middleName,
        namePrefix: contact.namePrefix,
        nameSuffix: contact.nameSuffix,
        company: contact.company,
      )
      ..phoneNumbers = [for (final p in contact.phoneNumbers) obx.ContactPhone(number: p.number, label: p.label)]
      ..emailAddresses = [for (final e in contact.emailAddresses) obx.ContactEmail(address: e.address, label: e.label)];

/// Updates scalar fields on an existing attached [obx.ContactV2] in place so
/// its `ToMany<Handle>` relation links are preserved across upserts.
void applyContactV2FieldsToObx(obx.ContactV2 target, ContactV2 source) {
  target.displayName = source.displayName;
  target.nativeContactId = source.nativeContactId;
  target.avatarPath = source.avatarPath;
  target.addresses = List<String>.of(source.addresses);
  target.isNative = source.isNative;
  target.nickname = source.nickname;
  target.firstName = source.firstName;
  target.lastName = source.lastName;
  target.middleName = source.middleName;
  target.namePrefix = source.namePrefix;
  target.nameSuffix = source.nameSuffix;
  target.company = source.company;
  target.phoneNumbers = [for (final p in source.phoneNumbers) obx.ContactPhone(number: p.number, label: p.label)];
  target.emailAddresses = [
    for (final e in source.emailAddresses) obx.ContactEmail(address: e.address, label: e.label),
  ];
}

/// Maps an ObjectBox [obx.CustomGroup] into a pure [CustomGroup] domain entity.
CustomGroup customGroupFromObx(obx.CustomGroup row, {List<int>? chatIds}) => CustomGroup(
  id: row.id,
  name: row.name,
  sortOrder: row.sortOrder,
  showUnreadBadge: row.showUnreadBadge,
  chatIds: chatIds,
);

/// Maps a pure [CustomGroup] domain entity into an ObjectBox [obx.CustomGroup].
obx.CustomGroup customGroupToObx(CustomGroup group, {int? overrideId}) => obx.CustomGroup(
  id: overrideId ?? ((group.id != null && group.id! > 0) ? group.id : 0),
  name: group.name,
  sortOrder: group.sortOrder,
  showUnreadBadge: group.showUnreadBadge,
);

/// Maps an ObjectBox [obx.ThemeStruct] into a pure [ThemeStruct] domain entity.
///
/// Falls back to [ThemeStruct.defaultLightThemeData] if persisted JSON is malformed.
ThemeStruct themeFromObx(obx.ThemeStruct row) {
  var themeData = ThemeStruct.defaultLightThemeData;
  try {
    themeData = ThemeStruct.themeDataFromJson(row.dbThemeData);
  } catch (_) {}
  return ThemeStruct(
    id: row.id,
    name: row.name,
    gradientBg: row.gradientBg,
    googleFont: row.googleFont,
    themeData: themeData,
  );
}

/// Maps a pure [ThemeStruct] domain entity into an ObjectBox [obx.ThemeStruct].
obx.ThemeStruct themeToObx(ThemeStruct theme, {int? overrideId}) => obx.ThemeStruct(
  id: overrideId ?? ((theme.id != null && theme.id! > 0) ? theme.id : 0),
  name: theme.name,
  gradientBg: theme.gradientBg,
  googleFont: (theme.googleFont == null || theme.googleFont!.isEmpty) ? 'Default' : theme.googleFont!,
  dbThemeData: theme.dbThemeData,
);

/// Maps an ObjectBox [obx.FCMData] into a pure [FCMData] domain entity.
FCMData fcmDataFromObx(obx.FCMData row) => FCMData(
  id: row.id,
  projectID: row.projectID,
  storageBucket: row.storageBucket,
  apiKey: row.apiKey,
  firebaseURL: row.firebaseURL,
  clientID: row.clientID,
  applicationID: row.applicationID,
);

/// Maps a pure [FCMData] domain entity into an ObjectBox [obx.FCMData].
obx.FCMData fcmDataToObx(FCMData data, {int? overrideId}) => obx.FCMData(
  id: overrideId ?? ((data.id != null && data.id! > 0) ? data.id : 0),
  projectID: data.projectID,
  storageBucket: data.storageBucket,
  apiKey: data.apiKey,
  firebaseURL: data.firebaseURL,
  clientID: data.clientID,
  applicationID: data.applicationID,
);
