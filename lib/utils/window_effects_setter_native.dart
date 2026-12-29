import 'dart:ui' show Color;

import 'package:flutter_acrylic/flutter_acrylic.dart';

/// Applies the native desktop window effect via `flutter_acrylic`.
Future<void> applyPlatformWindowEffect({required WindowEffect effect, required Color color, required bool dark}) =>
    Window.setEffect(effect: effect, color: color, dark: dark);
