import 'package:bluebubbles/database/models.dart';
import 'package:bluebubbles/services/backend/actions/custom_group_actions.dart';
import 'package:bluebubbles/services/services.dart';

class CustomGroupInterface {
  static Future<List<CustomGroup>> getAll() {
    return CustomGroupRepo.getAll();
  }

  static Future<CustomGroup> create({required String name, required List<String> chatGuids}) async {
    final id = await CustomGroupActions.create({'name': name, 'chatGuids': chatGuids});
    EventDispatcherSvc.emit('custom-groups-updated', null);
    return (await CustomGroupRepo.findById(id))!;
  }

  static Future<CustomGroup> rename({required int id, required String name}) async {
    final resultId = await CustomGroupActions.rename({'id': id, 'name': name});
    EventDispatcherSvc.emit('custom-groups-updated', null);
    return (await CustomGroupRepo.findById(resultId))!;
  }

  static Future<CustomGroup> updateChats({required int id, required List<String> chatGuids}) async {
    final resultId = await CustomGroupActions.updateChats({'id': id, 'chatGuids': chatGuids});
    EventDispatcherSvc.emit('custom-groups-updated', null);
    return (await CustomGroupRepo.findById(resultId))!;
  }

  static Future<CustomGroup> setShowUnreadBadge({required int id, required bool value}) async {
    final resultId = await CustomGroupActions.setShowUnreadBadge({'id': id, 'value': value});
    EventDispatcherSvc.emit('custom-groups-updated', null);
    return (await CustomGroupRepo.findById(resultId))!;
  }

  static Future<void> reorder({required List<int> ids}) async {
    await CustomGroupRepo.reorder(ids);
    EventDispatcherSvc.emit('custom-groups-updated', null);
  }

  static Future<void> delete({required int id}) async {
    await CustomGroupRepo.deleteById(id);
    EventDispatcherSvc.emit('custom-groups-updated', null);
  }
}
