import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/services.dart';

class HandleActions {
  static Future<int> saveHandleAsync(dynamic data) async {
    final handleData = data['handleData'] as Map<String, dynamic>;
    final updateColor = data['updateColor'] as bool;
    final matchOnOriginalROWID = data['matchOnOriginalROWID'] as bool;

    final handle = Handle.fromMap(handleData);
    await handle.updateFormattedAddress();

    Handle? existing;
    if (matchOnOriginalROWID && handle.originalROWID != null) {
      existing = await HandleRepo.findByOriginalRowId(handle.originalROWID!, hydrateContacts: false);
    } else {
      existing = await HandleRepo.findByUniqueKey(handle.uniqueAddressAndService, hydrateContacts: false);
    }

    if (existing != null) {
      handle.id = existing.id;
      handle.originalROWID ??= existing.originalROWID;
    }

    if (!updateColor) {
      handle.color = existing?.color ?? handle.color;
    }

    final saved = await HandleRepo.upsertHandle(handle);
    if (updateColor && handle.color == null && saved.id != null) {
      await HandleRepo.updateColor(saved.id!, null);
    }
    return saved.id!;
  }

  static Future<List<int>> bulkSaveHandlesAsync(dynamic data) async {
    final handlesData = (data['handlesData'] as List).cast<Map<String, dynamic>>();
    final matchOnOriginalROWID = data['matchOnOriginalROWID'] as bool;

    final handles = handlesData.map((e) => Handle.fromMap(e)).toList();

    for (final h in handles) {
      await h.updateFormattedAddress();
    }

    if (matchOnOriginalROWID) {
      final rowIds = [for (final h in handles) ?h.originalROWID];
      if (rowIds.isNotEmpty) {
        final existingHandles = await HandleRepo.findManyByOriginalRowIds(rowIds, hydrateContacts: false);
        final byRowId = <int, Handle>{};
        for (final existing in existingHandles) {
          if (existing.originalROWID != null) {
            byRowId.putIfAbsent(existing.originalROWID!, () => existing);
          }
        }
        for (final h in handles) {
          final existing = h.originalROWID != null ? byRowId[h.originalROWID!] : null;
          if (existing != null) {
            h.id = existing.id;
          }
        }
      }
    }

    final saved = await HandleRepo.bulkUpsertHandles(handles);
    return [for (final h in saved) ?h.id];
  }

  static Future<int?> findOneHandleAsync(dynamic data) async {
    final id = data['id'] as int?;
    final originalROWID = data['originalROWID'] as int?;
    final address = data['address'] as String?;
    final service = data['service'] as String?;

    Handle? result;
    if (id != null && id != 0) {
      result =
          await HandleRepo.findById(id, hydrateContacts: false) ??
          await HandleRepo.findByOriginalRowId(id, hydrateContacts: false);
    } else if (originalROWID != null) {
      result = await HandleRepo.findByOriginalRowId(originalROWID, hydrateContacts: false);
    } else if (address != null && service != null) {
      result = await HandleRepo.findByUniqueKey('$address/$service', hydrateContacts: false);
    }

    return result?.id;
  }

  static Future<List<int>> findHandlesAsync(dynamic data) async {
    final results = await HandleRepo.getAll(hydrateContacts: false);
    return [for (final h in results) ?h.id];
  }
}
