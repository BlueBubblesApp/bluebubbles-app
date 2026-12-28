import 'dart:typed_data';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/services/backend/actions/contact_v2_actions.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as fc;
import 'package:get_it/get_it.dart';

/// ContactV2Interface bridges UI services to heavy contact sync pipelines
/// (via [TaskRunnerSvc] / [GlobalIsolate] on native, inline on web) and
/// delegates routine contact queries directly to [ContactRepo].
class ContactV2Interface {
  static Map<String, dynamic> _accountFilterData() {
    final accountName = SettingsSvc.settings.contactSyncAccountName.value;
    final accountType = SettingsSvc.settings.contactSyncAccountType.value;
    if (accountName == null || accountType == null) return {};
    return {'accountName': accountName, 'accountType': accountType};
  }

  /// Fetch all contacts from the device/server and match them to existing handles.
  static Future<List<int>> syncContactsToHandles() {
    final data = {..._accountFilterData(), 'isV2Server': SettingsSvc.serverDetails.isV2Server};
    return TaskRunnerSvc.runHeavy(
      'syncContactsToHandles',
      () => ContactV2Actions.syncContactsToHandles(data),
      onNativeIsolate: isIsolate
          ? null
          : () => GetIt.I<GlobalIsolate>().send<List<int>>(IsolateRequestType.syncContactsToHandles, input: data),
    );
  }

  /// Same as [syncContactsToHandles], but also returns device & matched counts.
  static Future<Map<String, dynamic>> syncContactsToHandlesWithStats() {
    final data = {..._accountFilterData(), 'isV2Server': SettingsSvc.serverDetails.isV2Server};
    return TaskRunnerSvc.runHeavy(
      'syncContactsToHandlesWithStats',
      () => ContactV2Actions.syncContactsToHandlesWithStats(data),
      onNativeIsolate: isIsolate
          ? null
          : () => GetIt.I<GlobalIsolate>().send<Map<String, dynamic>>(
              IsolateRequestType.syncContactsToHandlesWithStats,
              input: data,
            ),
    );
  }

  /// Returns each on-device account with contacts, plus a live contact count per account.
  static Future<List<Map<String, dynamic>>> getAccountContactCounts() {
    return TaskRunnerSvc.runHeavy(
      'getAccountContactCounts',
      () => ContactV2Actions.getAccountContactCounts(<String, dynamic>{}),
      onNativeIsolate: isIsolate
          ? null
          : () async {
              final result = await GetIt.I<GlobalIsolate>().send<List<dynamic>>(
                IsolateRequestType.getAccountContactCounts,
                input: <String, dynamic>{},
              );
              return result.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            },
    );
  }

  /// Get all stored ContactV2 IDs (nativeContactId) for comparison.
  static Future<List<String>> getStoredContactIds() async {
    final all = await ContactRepo.getAll(hydrateHandles: false);
    return all.map((c) => c.nativeContactId).toList();
  }

  /// Find a single ContactV2 by native contact ID.
  static Future<ContactV2?> findOneContact({required String nativeContactId}) {
    return ContactRepo.findByNativeId(nativeContactId, hydrateHandles: true);
  }

  /// Get ContactV2 entities for a list of Handle IDs.
  static Future<List<ContactV2>> getContactsForHandles({required List<int> handleIds}) async {
    if (handleIds.isEmpty) return const [];
    final byHandle = await ContactRepo.getContactsForHandleIds(handleIds);
    final seenIds = <int>{};
    final contacts = <ContactV2>[];
    for (final list in byHandle.values) {
      for (final contact in list) {
        if (contact.id != 0 && seenIds.add(contact.id)) {
          contacts.add(contact);
        }
      }
    }
    return contacts;
  }

  /// Get a contact by address (email or phone number).
  static Future<ContactV2?> getContactByAddress({required String address}) {
    return ContactRepo.findByAddress(address, hydrateHandles: true);
  }

  /// Get all contacts from the database.
  static Future<List<ContactV2>> getAllContacts() {
    return ContactRepo.getAll(hydrateHandles: true);
  }

  /// Returns live flutter_contacts Contact objects so the chat creator can
  /// display contacts not yet linked to existing handles.
  static Future<List<fc.Contact>> getAddressBook() async {
    return await fc.FlutterContacts.getAll(
      properties: {...fc.ContactProperties.allProperties, fc.ContactProperty.photoThumbnail},
    );
  }

  /// Get avatar data for a contact.
  static Future<Uint8List?> getContactAvatar({required String nativeContactId}) {
    final data = {'nativeContactId': nativeContactId};
    return TaskRunnerSvc.runHeavy(
      'getContactAvatar',
      () => ContactV2Actions.getContactAvatar(data),
      onNativeIsolate: isIsolate
          ? null
          : () => GetIt.I<GlobalIsolate>().send<Uint8List?>(IsolateRequestType.getContactAvatar, input: data),
    );
  }

  /// Uploads contacts to the server.
  static Future<void> uploadContacts(List<Map<String, dynamic>> contacts, {required String deviceId}) {
    final data = {'contacts': contacts, 'deviceId': deviceId, 'isV2Server': SettingsSvc.serverDetails.isV2Server};
    return TaskRunnerSvc.runHeavy(
      'uploadContacts',
      () => ContactV2Actions.uploadContacts(data),
      onNativeIsolate: isIsolate
          ? null
          : () => GetIt.I<GlobalIsolate>().send<void>(IsolateRequestType.uploadContactsV2, input: data),
    );
  }
}
