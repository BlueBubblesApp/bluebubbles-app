import 'dart:ffi';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Whether another app owns the current Windows clipboard, so the same text
/// copied elsewhere does not inherit in-app formatting.
///
/// Only Windows exposes who copied last; returns `false` on non-Windows
/// platforms or when the clipboard owner cannot be determined.
bool isWindowsClipboardFromElsewhere() {
  if (!Platform.isWindows) return false;
  final owner = GetClipboardOwner().value;
  if (owner.address == 0) return false;
  return using((arena) {
    final pid = arena<Uint32>();
    GetWindowThreadProcessId(owner, pid);
    return pid.value != GetCurrentProcessId();
  });
}

/// Reads a `REG_DWORD` value from `HKEY_CURRENT_USER\[subKey]\[valueName]`.
///
/// Returns `null` on non-Windows platforms or when the key/value is absent.
int? readWindowsRegistryDword(String subKey, String valueName) {
  if (!Platform.isWindows) return null;
  return using((arena) {
    final data = arena<Uint32>();
    final size = arena<Uint32>()..value = sizeOf<Uint32>();
    final result = RegGetValue(
      HKEY_CURRENT_USER,
      arena.pcwstr(subKey),
      arena.pcwstr(valueName),
      RRF_RT_REG_DWORD,
      null,
      data.cast(),
      size,
    );
    return result == ERROR_SUCCESS ? data.value : null;
  });
}

/// Reads the accent shade Start, the taskbar, and notifications are drawn in
/// on Windows (the sixth of the eight colors in `AccentPalette`).
///
/// Returns `null` on non-Windows platforms or when the registry value is absent.
Color? readWindowsAccentShade() {
  if (!Platform.isWindows) return null;
  return using((arena) {
    final data = arena<Uint8>(32);
    final size = arena<Uint32>()..value = 32;
    final result = RegGetValue(
      HKEY_CURRENT_USER,
      arena.pcwstr(r'Software\Microsoft\Windows\CurrentVersion\Explorer\Accent'),
      arena.pcwstr('AccentPalette'),
      RRF_RT_REG_BINARY,
      null,
      data.cast(),
      size,
    );
    if (result != ERROR_SUCCESS || size.value < 24) return null;
    return Color.fromARGB(255, data[20], data[21], data[22]);
  });
}
