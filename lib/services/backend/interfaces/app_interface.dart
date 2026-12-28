import 'package:bluebubbles/env.dart';
import 'package:bluebubbles/helpers/types/constants.dart';
import 'package:bluebubbles/models/models.dart' show AppUpdateInfo;
import 'package:bluebubbles/services/backend/actions/app_actions.dart';
import 'package:get_it/get_it.dart';
import 'package:bluebubbles/services/isolates/global_isolate.dart';

class AppInterface {
  static Future<AppUpdateInfo> checkForUpdate({AppUpdateChannel? channel}) async {
    final data = {'channel': channel?.index};

    late Map<String, dynamic> response;
    if (isIsolate) {
      response = await AppActions.checkForUpdate(data);
    } else {
      response = await GetIt.I<GlobalIsolate>().send<Map<String, dynamic>>(
        IsolateRequestType.checkForUpdate,
        input: data,
      );
    }

    return AppUpdateInfo.fromMap(response);
  }
}
