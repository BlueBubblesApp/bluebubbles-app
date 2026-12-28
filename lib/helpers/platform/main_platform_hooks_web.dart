import 'package:bluebubbles/app/wrappers/titlebar_wrapper.dart';
import 'package:flutter/widgets.dart';

bool get isWaylandSession => false;

void Function()? attachDesktopSplashStatus({required bool bubble, required List<String> arguments}) => null;

Future<void> showDesktopMigrationWindow(void Function()? detachSplashStatus) async {}

void initNativeHttpOverrides() {}

void initNativeMediaKit() {}

Future<void> initNativeTimeZone() async {}

void initMobileMlKit() {}

Future<void> initDesktopWindowAndServices({
  required List<String> arguments,
  required void Function()? detachSplashStatus,
}) async {}

Widget buildSecureAppWrapper({required BuildContext context, required Widget child}) => TitleBarWrapper(child: child);

Future<void> initDesktopPostFrameServices({
  required BuildContext Function() getContext,
  required bool Function() isMounted,
}) async {}

void requestAndroidNotificationPermissionIfNeeded() {}

void disposeDesktopWindowListener() {}
