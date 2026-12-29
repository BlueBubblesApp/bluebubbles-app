import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/actions/handle_actions.dart';
import 'package:bluebubbles/services/services.dart';

class HandleInterface {
  static Future<Handle> saveHandleAsync({
    required Map<String, dynamic> handleData,
    required bool updateColor,
    required bool matchOnOriginalROWID,
  }) async {
    final handleId = await HandleActions.saveHandleAsync({
      'handleData': handleData,
      'updateColor': updateColor,
      'matchOnOriginalROWID': matchOnOriginalROWID,
    });

    final handle = await HandleRepo.findById(handleId);
    if (handle == null) {
      throw Exception('Failed to fetch handle with ID $handleId after save');
    }
    return handle;
  }

  static Future<List<Handle>> bulkSaveHandlesAsync({
    required List<Map<String, dynamic>> handlesData,
    required bool matchOnOriginalROWID,
  }) async {
    final handleIds = await HandleActions.bulkSaveHandlesAsync({
      'handlesData': handlesData,
      'matchOnOriginalROWID': matchOnOriginalROWID,
    });
    if (handleIds.isEmpty) return const [];
    return HandleRepo.findManyByIds(handleIds);
  }

  static Future<Handle?> findOneHandleAsync({int? id, int? originalROWID, String? address, String? service}) async {
    if (id != null && id != 0) {
      return await HandleRepo.findById(id) ?? await HandleRepo.findByOriginalRowId(id);
    }
    if (originalROWID != null) {
      return HandleRepo.findByOriginalRowId(originalROWID);
    }
    if (address != null && service != null) {
      return HandleRepo.findByUniqueKey('$address/$service');
    }
    return null;
  }

  static Future<List<Handle>> findHandlesAsync() {
    return HandleRepo.getAll();
  }
}
