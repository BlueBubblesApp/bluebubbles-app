class LaunchAtStartup {
  static String? get shortcutPath => null;

  static Future<bool> enable() async => false;

  static Future<bool> disable() async => false;

  static Future<void> revealShortcut() async {}

  static Future<void> setup(String appName, bool minimized) async {}
}
