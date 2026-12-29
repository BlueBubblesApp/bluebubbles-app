import 'package:bluebubbles/helpers/backend/settings_helpers.dart';
import 'package:bluebubbles/utils/logger/logger.dart';
import 'package:bluebubbles/helpers/helpers.dart';
import 'package:bluebubbles/services/services.dart';
import 'package:dio/dio.dart';
import 'package:firebase_dart/firebase_dart.dart';
import 'package:firebase_dart/implementation/pure_dart.dart';
import 'package:firebase_dart/src/firestore.dart' show FirebaseFirestore;
import 'package:flutter/foundation.dart';
import 'package:get/get.dart' hide Response;
import 'package:bluebubbles/database/models.dart';

FirebaseDatabaseService fdb = Get.isRegistered<FirebaseDatabaseService>()
    ? Get.find<FirebaseDatabaseService>()
    : Get.put(FirebaseDatabaseService());

class FirebaseDatabaseService extends GetxService {
  @override
  void onInit() {
    super.onInit();
    if (Capabilities.isDesktopOs || Capabilities.isWeb) {
      FirebaseDart.setup(platform: Platform.web(currentUrl: Uri.base.toString(), isMobile: false, isOnline: true));
    }
  }

  String? getClientId() {
    if (Capabilities.isWeb && (kDebugMode || Uri.base.toString().contains("tneotia.github.io"))) {
      return '500464701389-5u2eogcqls1eljhu3hq825oed6iue1f0.apps.googleusercontent.com';
    }
    if (Capabilities.isWeb) return '500464701389-8trcdkcj7ni5l4dn6n7l795rhb1asnh3.apps.googleusercontent.com';
    if (Capabilities.isDesktopOs) return '500464701389-18rfq995s6dqo3e5d3n2e7i3ljr0uc9i.apps.googleusercontent.com';
    return null;
  }

  String? getServerClientId() {
    if (Capabilities.isAndroid) {
      return '500464701389-8trcdkcj7ni5l4dn6n7l795rhb1asnh3.apps.googleusercontent.com';
    }
    return null;
  }

  Future<bool> fetchFirebaseConfig() async {
    try {
      final response = await HttpSvc.fcm.getServiceAccount();
      Map<String, dynamic>? data = response.data["data"];
      if (!isNullOrEmpty(data)) {
        FCMData newData = FCMData.fromMap(data!);
        await SettingsSvc.saveFcmData(newData, wait: true);
      }
    } catch (e, s) {
      Logger.error("Failed to fetch Firebase Config!", error: e, trace: s);
      if (e is Response && e.statusCode == 404) {
        await SettingsSvc.deleteFcmData();
      }

      return false;
    }

    return true;
  }

  /// Fetch the new server URL from the Firebase Database
  ///
  /// The fetched URL is always saved with `force: true`, which restarts the socket
  /// as a side effect. Callers that restart the socket themselves should pass
  /// [restartSocket] as false so the connection isn't torn down twice in a row.
  Future<String?> fetchNewUrl({bool restartSocket = true}) async {
    // Make sure setup is complete and we have valid data
    if (!SettingsSvc.settings.finishedSetup.value) return null;
    if (SettingsSvc.fcmData.isNull) {
      Logger.error("Firebase Data was null when fetching new URL!");
      return null;
    }

    try {
      String? url;
      Logger.info("Fetching new server URL from Firebase");
      // Use firebase_dart on web and desktop
      if (Capabilities.isWeb || Capabilities.isDesktopOs) {
        // Instantiate the FirebaseDatabase, and try to access the serverUrl field
        final defaultOptions = FirebaseOptions(
          apiKey: SettingsSvc.fcmData.apiKey ?? '',
          appId: SettingsSvc.fcmData.applicationID ?? '',
          messagingSenderId: '',
          projectId: SettingsSvc.fcmData.projectID ?? '',
          databaseURL: SettingsSvc.fcmData.firebaseURL,
        );

        late final FirebaseApp app;
        if (Firebase.apps.isEmpty) {
          app = await Firebase.initializeApp(options: defaultOptions);
        } else {
          final existing = Firebase.apps.first;
          final opts = existing.options;
          final matches =
              opts.apiKey == defaultOptions.apiKey &&
              opts.appId == defaultOptions.appId &&
              opts.projectId == defaultOptions.projectId &&
              opts.databaseURL == defaultOptions.databaseURL;
          if (matches) {
            app = existing;
          } else {
            await existing.delete();
            app = await Firebase.initializeApp(options: defaultOptions);
          }
        }

        if (!isNullOrEmpty(SettingsSvc.fcmData.firebaseURL)) {
          final FirebaseDatabase db = FirebaseDatabase(app: app);
          final DatabaseReference ref = db.reference().child('config').child('serverUrl');

          final Event event = await ref.onValue.first;
          url = sanitizeServerAddress(address: event.snapshot.value);
        } else {
          final FirebaseFirestore db = FirebaseFirestore.instanceFor(app: app);
          final doc = await db.collection("server").doc("config").get();
          if (doc.data()?['serverUrl'] != null) {
            url = sanitizeServerAddress(address: doc.data()!['serverUrl']);
          }
        }
      } else {
        // First, try to auth with FCM with the current data
        Logger.info('Authenticating with FCM', tag: 'FCM-Auth');
        await MethodChannelSvc.actions.firebaseAuth(fcmData: SettingsSvc.fcmData.toMap());
        url = sanitizeServerAddress(address: await MethodChannelSvc.actions.getServerUrl());
      }

      await saveNewServerUrl(
        url ?? SettingsSvc.settings.serverAddress.value,
        force: true,
        restartSocket: restartSocket,
      );
      return url;
    } catch (e, s) {
      Logger.error("Failed to fetch URL!", error: e, trace: s);
      return null;
    }
  }
}
