import 'dart:async';
import 'dart:convert';

import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/backend/interfaces/contact_v2_interface.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as fc;
import 'package:get_it/get_it.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:universal_io/io.dart';

// ignore: non_constant_identifier_names
ContactServiceV2 get ContactsSvcV2 => GetIt.I<ContactServiceV2>();

/// How [ContactServiceV2.setNativeContactPhoto] went
enum ContactPhotoUpdate {
  updated,

  /// The user didn't let BlueBubbles edit contacts
  noPermission,

  /// The contact is no longer on the device
  missing,
  failed,
}

/// ContactServiceV2 - UI-side service for the new contact architecture
/// This service manages the state and triggers isolate operations
/// Follows the architecture outlined in FR-1.md Section III
class ContactServiceV2 {
  final tag = "ContactServiceV2";

  /// Trailing debounce for device contact change events while the app is in the
  /// foreground — an account sync (e.g. Google Contacts) fires many change events
  /// in a burst, and each full sync is an expensive Contacts Provider sweep.
  static const Duration _contactChangeDebounce = Duration(seconds: 30);

  /// Minimum time between OS permission re-checks on app resume while the last
  /// known status is `granted` or `permanentlyDenied` — states unlikely to have
  /// changed since the last check. A plain `denied` status is re-checked on
  /// every resume instead (see [refreshPermissionStatusOnResume]), since that's
  /// the state most likely to change from outside the app (user grants access
  /// via system Settings and switches back).
  static const Duration _permissionRecheckThrottle = Duration(minutes: 15);

  /// Last known permission status, used to decide whether
  /// [refreshPermissionStatusOnResume] should throttle its re-check.
  PermissionStatus? _lastKnownPermissionStatus;

  /// Whether we have permission to access contacts
  bool _hasContactAccess = false;

  void Function(void)? _contactChangeListener;
  StreamSubscription<void>? _contactChangeSubscription;
  Timer? _contactChangeDebounceTimer;

  /// Set when contact change events arrive while the app is backgrounded;
  /// consumed by [runPendingContactSync] on the next app resume.
  bool _pendingContactSync = false;

  bool get hasContactAccessSync {
    return _hasContactAccess;
  }

  /// Check if we have contact access permission
  Future<bool> get hasContactAccess async {
    if (_hasContactAccess) return true;
    _hasContactAccess = await _canAccessContacts();
    return _hasContactAccess;
  }

  /// Check if we can access contacts
  Future<bool> _canAccessContacts() async {
    if (!Capabilities.hasNativeContacts) {
      return SettingsSvc.getServerDetails().supportsContactsApi;
    } else {
      final status = await Permission.contacts.status;
      _lastKnownPermissionStatus = status;
      return status.isGranted;
    }
  }

  /// Request contact permission from the user
  Future<bool> requestContactPermission() async {
    if (!Capabilities.hasNativeContacts) return false;

    final status = await Permission.contacts.request();
    _lastKnownPermissionStatus = status;
    _hasContactAccess = status.isGranted;

    if (_hasContactAccess) {
      Logger.info('[ContactServiceV2] Contact permission granted');
    } else {
      Logger.warn('[ContactServiceV2] Contact permission denied');
    }

    return _hasContactAccess;
  }

  /// Re-check the OS contacts permission status on app resume.
  ///
  /// A plain [PermissionStatus.denied] (never granted, or deniable again) is
  /// re-checked on every call — it's the state most likely to have changed
  /// from outside the app (the user grants access via system Settings and
  /// switches back), and the check itself is a cheap platform-channel status
  /// query. [PermissionStatus.granted] and [PermissionStatus.permanentlyDenied]
  /// are unlikely to have changed since the last check, so those are throttled
  /// via a persisted last-checked timestamp (survives app restarts).
  Future<void> refreshPermissionStatusOnResume() async {
    if (!Capabilities.hasNativeContacts) return;

    final lastStatus = _lastKnownPermissionStatus;
    if (lastStatus == null || lastStatus == PermissionStatus.denied) {
      _hasContactAccess = await _canAccessContacts();
      return;
    }

    final lastCheckMillis = PrefsSvc.system.getLastContactPermissionCheck();
    final lastCheck = lastCheckMillis != null ? DateTime.fromMillisecondsSinceEpoch(lastCheckMillis) : null;
    if (lastCheck != null && DateTime.now().difference(lastCheck) < _permissionRecheckThrottle) {
      return;
    }

    _hasContactAccess = await _canAccessContacts();
    await PrefsSvc.system.setLastContactPermissionCheck(DateTime.now().millisecondsSinceEpoch);
  }

  /// Force a live re-check of the OS contacts permission status, bypassing
  /// the in-memory cache. Used by the Contacts Management page's "Refresh
  /// Status" action — unlike [requestContactPermission], this never shows
  /// the OS permission prompt.
  Future<bool> checkPermissionStatus() async {
    _hasContactAccess = await _canAccessContacts();
    return _hasContactAccess;
  }

  /// Returns each on-device account with contacts, plus a live contact count
  /// per account, for the Contacts Management page's account selector.
  Future<List<Map<String, dynamic>>> getAccountContactCounts() async {
    try {
      return await ContactV2Interface.getAccountContactCounts();
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error getting account contact counts', error: e, trace: stack);
      return [];
    }
  }

  /// Same as [syncContactsToHandles], but also returns the device contact
  /// count and matched-contact count — used by the Contacts Management
  /// page's manual refresh for diagnostic display.
  Future<Map<String, dynamic>> syncContactsToHandlesWithStats() async {
    const Map<String, dynamic> empty = {
      'affectedHandleIds': <int>[],
      'deviceContactCount': 0,
      'matchedContactCount': 0,
    };

    final access = await hasContactAccess;
    if (!access) return empty;

    try {
      final raw = await ContactV2Interface.syncContactsToHandlesWithStats();
      final affectedHandleIds = (raw['affectedHandleIds'] as List).cast<int>();
      await notifyHandlesUpdated(affectedHandleIds);
      return {
        'affectedHandleIds': affectedHandleIds,
        'deviceContactCount': raw['deviceContactCount'] as int? ?? 0,
        'matchedContactCount': raw['matchedContactCount'] as int? ?? 0,
      };
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error syncing contacts with stats', error: e, trace: stack);
      return empty;
    }
  }

  /// Initialize the contact service
  /// [headless] - If true, skips operations that require UI or user interaction (for isolate usage)
  Future<void> init({bool headless = false}) async {
    Logger.info('[ContactServiceV2] Initializing... (headless: $headless)');

    // We only want to call the sync operations if we're not in heardless mode.
    // The UI thread will invoke these methods on init, but should not wait for them to complete.
    // The isolate does not need to perform these operations on startup as no state is required.
    // The UI thread will use the notifyHandlesUpdated method to update UI components as needed.
    if (!headless) {
      await hasContactAccess;
      Logger.info('[ContactServiceV2] Contact access: $_hasContactAccess');
      // Desktop and Web pull from the server in the incremental sync that follows launch
      if (Capabilities.hasNativeContacts) await syncContactsToHandles(wait: false);

      // Subscribe to device contact change events (mobile only)
      if (Capabilities.hasNativeContacts) {
        _contactChangeListener = (_) => _onContactsDbChanged();
        _contactChangeSubscription = fc.FlutterContacts.onDatabaseChange.listen(_contactChangeListener!);
      }
    } else {
      Logger.info('[ContactServiceV2] Headless mode, skipping contact sync opeerations');
    }

    Logger.info('[ContactServiceV2] Initialization complete');
  }

  bool get _isAppAlive {
    if (!GetIt.I.isRegistered<LifecycleService>() || !GetIt.I.isReadySync<LifecycleService>()) return true;
    return LifecycleSvc.isAlive;
  }

  /// Handle a device contacts DB change event.
  ///
  /// While backgrounded, a full sync per change event hammers the Contacts Provider
  /// from a cached process — this is what triggered the "excessive binder traffic
  /// during cached" kills during overnight account syncs. Instead, mark a pending
  /// sync and run it once on the next app resume ([runPendingContactSync]).
  /// While foregrounded, coalesce event bursts with a trailing debounce.
  void _onContactsDbChanged() {
    _contactChangeDebounceTimer?.cancel();

    if (!_isAppAlive) {
      _pendingContactSync = true;
      Logger.debug('[ContactServiceV2] Contacts changed while backgrounded — deferring sync to next app resume');
      return;
    }

    _contactChangeDebounceTimer = Timer(_contactChangeDebounce, () {
      // The app may have been backgrounded while the debounce was pending.
      if (!_isAppAlive) {
        _pendingContactSync = true;
        return;
      }
      Logger.info('[ContactServiceV2] Contacts changed — running debounced sync');
      syncContactsToHandles(wait: false);
    });
  }

  /// Run a contact sync that was deferred because change events arrived while the
  /// app was backgrounded. Called on app resume; no-op when nothing is pending.
  Future<void> runPendingContactSync() async {
    if (!_pendingContactSync) return;
    _pendingContactSync = false;
    Logger.info('[ContactServiceV2] Running contact sync deferred from background');
    await syncContactsToHandles(wait: false);
  }

  Future<List<int>> syncContactsToHandles({bool wait = true}) async {
    final access = await hasContactAccess;
    if (!access) {
      Logger.warn('[ContactServiceV2] Cannot fetch contacts without permission');
      return [];
    }

    try {
      Logger.info('[ContactServiceV2] Starting contact fetch and match...');
      List<int> affectedHandleIds = [];

      if (wait) {
        affectedHandleIds = await ContactV2Interface.syncContactsToHandles();
        await notifyHandlesUpdated(affectedHandleIds);
      } else {
        // Fire and forget
        ContactV2Interface.syncContactsToHandles()
            .then((affectedHandleIds) {
              Logger.info(
                '[ContactServiceV2] Completed contact sync, notifying UI of ${affectedHandleIds.length} affected handles',
              );
              unawaited(notifyHandlesUpdated(affectedHandleIds));
            })
            .catchError((e, stack) {
              Logger.error('[ContactServiceV2] Error in async contact fetch and match', error: e, trace: stack);
            });
      }

      Logger.info('[ContactServiceV2] Completed contact fetch and match');
      return affectedHandleIds;
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error fetching and matching contacts', error: e, trace: stack);
      return [];
    }
  }

  /// Get a ContactV2 for a specific handle ID from Drift.
  Future<ContactV2?> getContactForHandle(int handleId) async {
    final access = await hasContactAccess;
    if (!access) return null;

    try {
      final map = await ContactRepo.getContactsForHandleIds([handleId]);
      final contacts = map[handleId];
      if (contacts == null || contacts.isEmpty) return null;
      return contacts.first;
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error getting contact for handle $handleId', error: e, trace: stack);
      return null;
    }
  }

  /// Get ContactV2 entities for multiple handle IDs from Drift.
  Future<List<ContactV2>> getContactsForHandles(List<int> handleIds) async {
    final access = await hasContactAccess;
    if (!access) return [];

    try {
      final map = await ContactRepo.getContactsForHandleIds(handleIds);
      final seenIds = <int>{};
      final result = <ContactV2>[];
      for (final contacts in map.values) {
        for (final contact in contacts) {
          if (seenIds.add(contact.id)) {
            result.add(contact);
          }
        }
      }
      return result;
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error getting contacts for handles', error: e, trace: stack);
      return [];
    }
  }

  /// Notify the UI that certain handles have been updated.
  /// Pushes fresh DB data into the HandleState registry so reactive Obx() widgets rebuild.
  Future<void> notifyHandlesUpdated(List<int> handleIds) async {
    if (handleIds.isEmpty) return;

    try {
      // Push refreshed Handle data (with hydrated contacts) into the HandleState registry
      final refreshed = await HandleRepo.findManyByIds(handleIds, hydrateContacts: true);
      if (refreshed.isNotEmpty) HandleSvc.updateHandleStates(refreshed);

      // Update chats that have these handles as participants
      // This ensures chat titles and headers reflect the new contact names
      await _updateChatsForHandles(handleIds);
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error notifying handles updated', error: e, trace: stack);
    }
  }

  /// Update chats that contain the affected handles
  Future<void> _updateChatsForHandles(List<int> handleIds) async {
    try {
      // Check if ChatsService is available yet (it might not be during initial startup)
      if (!GetIt.I.isRegistered<ChatsService>() || handleIds.isEmpty) {
        return;
      }

      final idSet = handleIds.toSet();
      final ChatsService chats = GetIt.I<ChatsService>();

      // Identify only affected loaded chats instead of reloading every chat in the DB.
      final affectedChatIds = <int>[];
      for (final state in chats.chatStates.values) {
        final chatId = state.chat.id;
        if (chatId != null && state.chat.handles.any((p) => idSet.contains(p.id))) {
          affectedChatIds.add(chatId);
        }
      }
      if (affectedChatIds.isEmpty) return;

      final affectedChats = await ChatRepo.findByIds(affectedChatIds);
      for (final chat in affectedChats) {
        // override: false updates ChatState fields/handles without forcing O(N) list
        // repositioning when sort order did not change.
        chats.updateChat(chat, override: false, immediate: false);
      }
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error updating chats for handles', error: e, trace: stack);
    }
  }

  /// Get a contact by address (email or phone number)
  /// This will search through all contacts to find a match
  Future<ContactV2?> getContact(String address) async {
    try {
      return await ContactRepo.findByAddress(address);
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error getting contact by address', error: e, trace: stack);
      return null;
    }
  }

  /// Match a handle to its associated contact
  /// Returns the contact if found, null otherwise
  Future<ContactV2?> matchHandleToContact(Handle handle) async {
    if (!_hasContactAccess) return null;

    try {
      final contact = await getContactForHandle(handle.id!);
      return contact;
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error matching handle to contact', error: e, trace: stack);
      return null;
    }
  }

  /// Get all contacts from the database
  /// Returns a list of all ContactV2 entities
  Future<List<ContactV2>> getAllContacts() async {
    try {
      return await ContactRepo.getAll();
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error getting all contacts', error: e, trace: stack);
      return [];
    }
  }

  /// Get avatar data for a contact by ID
  /// Returns the avatar as Uint8List if available
  Future<Uint8List?> getContactAvatar(String nativeContactId) async {
    try {
      return await ContactV2Interface.getContactAvatar(nativeContactId: nativeContactId);
    } catch (e, stack) {
      Logger.error('[ContactServiceV2] Error getting contact avatar', error: e, trace: stack);
      return null;
    }
  }

  /// Sets [photo] as the photo of the device contact [nativeContactId], then links contacts to handles again so the
  /// new avatar shows. Android only: desktop has no address book to write to.
  Future<ContactPhotoUpdate> setNativeContactPhoto(String nativeContactId, Uint8List photo) async {
    if (!Capabilities.hasNativeContacts) throw UnsupportedError('Device contacts are only writable on mobile');
    try {
      if (await fc.FlutterContacts.permissions.request(fc.PermissionType.readWrite) != fc.PermissionStatus.granted) {
        return ContactPhotoUpdate.noPermission;
      }
      _hasContactAccess = true;
      // Fetched with every property, since an update writes the whole contact back
      final contact = await fc.FlutterContacts.get(nativeContactId, properties: fc.ContactProperties.all);
      if (contact == null) return ContactPhotoUpdate.missing;
      await fc.FlutterContacts.update(contact.copyWith(photo: fc.Photo(fullSize: photo)));
      await syncContactsToHandles();
      return ContactPhotoUpdate.updated;
    } catch (e, stack) {
      Logger.warn('Could not update the photo of contact $nativeContactId', error: e, trace: stack, tag: tag);
      return ContactPhotoUpdate.failed;
    }
  }

  /// Fetch contacts from the server with optional verbose logging.
  /// This is a diagnostic/troubleshoot helper — primary sync uses [syncContactsToHandles].
  Future<List<ContactV2>> fetchNetworkContacts({Function(String)? logger}) async {
    final networkContacts = <ContactV2>[];
    logger?.call("Fetching contacts from server...");
    try {
      final serverContacts = await HttpSvc.contact.fetchAllPages(
        isV2Server: SettingsSvc.serverDetails.isV2Server,
        withAvatars: true,
      );

      if (serverContacts.isNotEmpty) {
        logger?.call("Found contacts!");
        for (final map in serverContacts) {
          final displayName = getDisplayName(map['displayName'], map['firstName'], map['lastName']);
          final phones = (map['phoneNumbers'] as List<dynamic>? ?? [])
              .map((e) => ContactPhone(number: e['address'].toString(), label: e['label']?.toString() ?? ''))
              .toList();
          final emails = (map['emails'] as List<dynamic>? ?? [])
              .map((e) => ContactEmail(address: e['address'].toString(), label: e['label']?.toString() ?? ''))
              .toList();

          if (emails.isEmpty && phones.isEmpty) {
            logger?.call("Contact has no saved addresses: $displayName");
          }
          logger?.call("Parsing contact: $displayName");

          final c = ContactV2(
            nativeContactId: (map['id'] ?? displayName).toString(),
            displayName: displayName,
            firstName: map['firstName']?.toString(),
            lastName: map['lastName']?.toString(),
          );
          c.phoneNumbers = phones;
          c.emailAddresses = emails;

          if (!isNullOrEmpty(map['avatar'])) {
            try {
              final bytes = base64Decode(map['avatar'].toString());
              final fileName = '${sanitizeFileName(c.nativeContactId)}.jpg';
              if (!Capabilities.hasLocalFileSystem) {
                await MediaStoreSvc.writeCachedAsset(MediaCacheNamespace.contactAvatars, fileName, bytes);
                c.avatarPath = CachedAssetImageProvider.formatUri(MediaCacheNamespace.contactAvatars, fileName);
              } else {
                final avatarsDir = Directory(FilesystemSvc.contactAvatarsPath);
                if (!avatarsDir.existsSync()) avatarsDir.createSync(recursive: true);
                // Sanitized — the ID comes from the server (macOS IDs look like
                // `<uuid>:ABPerson`) and may carry characters that are reserved in a
                // file name. Must match the naming in ContactV2Actions._saveContactAvatar.
                final file = File('${avatarsDir.path}/$fileName');
                await file.writeAsBytes(bytes);
                c.avatarPath = file.path;
              }
            } catch (_) {}
          }

          networkContacts.add(c);
        }
      } else {
        logger?.call("No contacts found!");
      }
      logger?.call("Finished contacts sync");
    } catch (e, s) {
      logger?.call("Got exception: $e");
      logger?.call(s.toString());
    }
    return networkContacts;
  }

  /// Remove the contact change listener and release resources
  void dispose() {
    _contactChangeDebounceTimer?.cancel();
    _contactChangeDebounceTimer = null;
    if (_contactChangeListener != null) {
      _contactChangeSubscription?.cancel();
      _contactChangeListener = null;
    }
  }
}
