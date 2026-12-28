import 'dart:ui' show Color;

/// Web stub — Win32 clipboard ownership is unavailable on web.
bool isWindowsClipboardFromElsewhere() => false;

/// Web stub — Windows registry is unavailable on web.
int? readWindowsRegistryDword(String subKey, String valueName) => null;

/// Web stub — Windows accent palette is unavailable on web.
Color? readWindowsAccentShade() => null;
